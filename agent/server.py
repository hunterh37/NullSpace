"""NULL SPACE agent.

Runs on your Mac. The Vision Pro app talks to it over the local network.

  GET  /health              liveness
  WS   /ws                  Packet Sky feed: {"type":"hello",...} then {"type":"flow","flow":{...}}
  GET  /city?repo=owner/name  Vuln City report for a public GitHub repo

Traffic source (pick with --source):
  lsof   (default) live TCP connections of this Mac, no root needed
  tshark DNS + TLS SNI from an interface you own (needs Wireshark's tshark)
  demo   synthetic feed, for when the network is hostile

Claude (Opus 5.5) labels endpoints and reviews code when credentials are available
(`ant auth login` or ANTHROPIC_API_KEY). Without them, heuristics still work.

Only capture traffic from devices you own.
"""
from __future__ import annotations

import argparse
import asyncio
import ipaddress
import json
import os
import random
import re
import shutil
import socket
import subprocess
import tempfile
import time
from pathlib import Path

from aiohttp import ClientSession, WSMsgType, web

from analyze import analyze_repo
from classify import Classifier

ORIGIN = {"lat": 42.3601, "lon": -71.0942, "label": "MIT · CAMBRIDGE"}

clients: set[web.WebSocketResponse] = set()
seen: dict[str, dict] = {}


# ---------------------------------------------------------------- geo

class Geo:
    """ip-api.com batch lookups (free, 15 req/min), cached."""

    def __init__(self) -> None:
        self.cache: dict[str, dict] = {}
        self.pending: set[str] = set()

    async def lookup(self, session: ClientSession, ips: list[str]) -> None:
        todo = [ip for ip in ips if ip not in self.cache][:100]
        if not todo:
            return
        try:
            async with session.post(
                "http://ip-api.com/batch?fields=status,query,lat,lon,city,country,org,as",
                json=todo, timeout=10,
            ) as r:
                for row in await r.json():
                    if row.get("status") == "success":
                        self.cache[row["query"]] = row
        except Exception as e:  # noqa: BLE001
            print("geo lookup failed:", e)


geo = Geo()


def is_public(ip: str) -> bool:
    try:
        a = ipaddress.ip_address(ip)
        return not (a.is_private or a.is_loopback or a.is_link_local or a.is_multicast or a.is_reserved)
    except ValueError:
        return False


def rdns(ip: str) -> str:
    try:
        return socket.gethostbyaddr(ip)[0]
    except Exception:  # noqa: BLE001
        return ip


# ---------------------------------------------------------------- sources

def lsof_connections() -> list[tuple[str, str]]:
    """(process, remote_ip) for established TCP connections."""
    try:
        out = subprocess.run(["lsof", "+c", "0", "-nP", "-iTCP", "-sTCP:ESTABLISHED"], capture_output=True, text=True, timeout=10).stdout
    except Exception:  # noqa: BLE001
        return []
    conns = []
    for line in out.splitlines()[1:]:
        parts = line.split()
        if len(parts) < 9:
            continue
        m = re.search(r"->\[?([0-9a-fA-F:.]+?)\]?:(\d+)$", parts[8])
        if m and is_public(m.group(1)):
            conns.append((parts[0].replace("\\x20", " "), m.group(1)))
    return conns


async def source_lsof(queue: asyncio.Queue) -> None:
    while True:
        for proc, ip in lsof_connections():
            await queue.put({"process": proc, "ip": ip, "domain": None})
        await asyncio.sleep(2)


async def source_tshark(queue: asyncio.Queue, iface: str) -> None:
    """DNS answers + TLS SNI. Gives real domain names, which classify far better than rDNS."""
    cmd = ["tshark", "-i", iface, "-l", "-T", "fields", "-E", "separator=|",
           "-e", "dns.qry.name", "-e", "dns.a", "-e", "tls.handshake.extensions_server_name", "-e", "ip.dst",
           "-Y", "dns.flags.response==1 or tls.handshake.type==1"]
    proc = await asyncio.create_subprocess_exec(*cmd, stdout=asyncio.subprocess.PIPE, stderr=asyncio.subprocess.DEVNULL)
    assert proc.stdout
    async for raw in proc.stdout:
        qname, answers, sni, dst = (raw.decode().rstrip("\n").split("|") + ["", "", "", ""])[:4]
        if sni and is_public(dst):
            await queue.put({"process": None, "ip": dst, "domain": sni})
        elif qname and answers:
            ip = answers.split(",")[0]
            if is_public(ip):
                await queue.put({"process": None, "ip": ip, "domain": qname})


async def source_demo(queue: asyncio.Queue) -> None:
    demo = json.loads((Path(__file__).parent / "demo_flows.json").read_text())
    while True:
        random.shuffle(demo)
        for f in demo:
            await queue.put({"ready": f})
            await asyncio.sleep(random.uniform(0.4, 1.4))


# ---------------------------------------------------------------- pipeline

async def pipeline(queue: asyncio.Queue, classifier: Classifier) -> None:
    async with ClientSession() as session:
        batch: list[dict] = []
        last = time.monotonic()
        while True:
            try:
                item = await asyncio.wait_for(queue.get(), timeout=1.0)
                if "ready" in item:
                    await broadcast({"type": "flow", "flow": item["ready"]})
                    continue
                key = item["domain"] or item["ip"]
                if key in seen:
                    seen[key]["count"] = seen[key].get("count", 1) + 1
                    continue
                seen[key] = {"pending": True}
                batch.append(item)
            except asyncio.TimeoutError:
                pass
            if batch and (len(batch) >= 12 or time.monotonic() - last > 3):
                last = time.monotonic()
                todo, batch = batch, []
                await geo.lookup(session, [i["ip"] for i in todo])
                async def name(ip: str) -> str:
                    try:
                        return await asyncio.wait_for(asyncio.to_thread(rdns, ip), 1.5)
                    except asyncio.TimeoutError:
                        return ip
                names = await asyncio.gather(*(name(i["ip"]) for i in todo))
                for i, n in zip(todo, names):
                    g = geo.cache.get(i["ip"], {})
                    i["org"] = g.get("org") or g.get("as")
                    if not i["domain"]:
                        i["domain"] = n if n != i["ip"] else (i["org"] or i["ip"])
                labels = await classifier.classify(todo)
                for i, lab in zip(todo, labels):
                    g = geo.cache.get(i["ip"])
                    if not g:
                        continue
                    key = i["domain"] or i["ip"]
                    flow = {
                        "id": key, "domain": i["domain"], "ip": i["ip"], "process": i["process"],
                        "lat": g["lat"], "lon": g["lon"], "city": g.get("city"), "country": g.get("country"),
                        "org": i.get("org"), "count": 1, **lab,
                    }
                    seen[key] = flow
                    await broadcast({"type": "flow", "flow": flow})


async def broadcast(msg: dict) -> None:
    data = json.dumps(msg)
    for ws in list(clients):
        try:
            await ws.send_str(data)
        except Exception:  # noqa: BLE001
            clients.discard(ws)


# ---------------------------------------------------------------- http

async def ws_handler(request: web.Request) -> web.WebSocketResponse:
    ws = web.WebSocketResponse(heartbeat=20)
    await ws.prepare(request)
    clients.add(ws)
    print(f"vision pro connected from {request.remote}")
    await ws.send_str(json.dumps({"type": "hello", **ORIGIN}))
    for f in list(seen.values()):
        if "lat" in f:
            await ws.send_str(json.dumps({"type": "flow", "flow": f}))
    async for msg in ws:
        if msg.type == WSMsgType.ERROR:
            break
    clients.discard(ws)
    return ws


async def city_handler(request: web.Request) -> web.Response:
    repo = request.query.get("repo", "").strip()
    if not re.fullmatch(r"[\w.-]+/[\w.-]+", repo):
        return web.Response(status=400, text="repo must look like owner/name")
    print(f"scanning {repo}…")
    try:
        report = await asyncio.to_thread(analyze_repo, repo)
    except Exception as e:  # noqa: BLE001
        return web.Response(status=500, text=str(e))
    print(f"  {len(report['files'])} files, {len(report['findings'])} findings via {report['engine']}")
    return web.json_response(report)


async def health(_: web.Request) -> web.Response:
    return web.json_response({"ok": True, "clients": len(clients), "endpoints": len(seen)})


def lan_ip() -> str:
    s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
    try:
        s.connect(("10.255.255.255", 1))
        return s.getsockname()[0]
    except Exception:  # noqa: BLE001
        return "127.0.0.1"
    finally:
        s.close()


def main() -> None:
    ap = argparse.ArgumentParser(description="NULL SPACE agent")
    ap.add_argument("--port", type=int, default=8787)
    ap.add_argument("--source", choices=["lsof", "tshark", "demo"], default="lsof")
    ap.add_argument("--iface", default="en0", help="interface for tshark")
    ap.add_argument("--origin", default=None, help="lat,lon,label of your desk")
    args = ap.parse_args()

    if args.origin:
        lat, lon, *label = args.origin.split(",")
        ORIGIN.update(lat=float(lat), lon=float(lon), label=(label[0] if label else "HOME").upper())
    if args.source == "tshark" and not shutil.which("tshark"):
        raise SystemExit("tshark not found: brew install --cask wireshark (or use --source lsof)")

    classifier = Classifier()
    queue: asyncio.Queue = asyncio.Queue()

    async def start(app: web.Application) -> None:
        src = {"lsof": lambda: source_lsof(queue),
               "tshark": lambda: source_tshark(queue, args.iface),
               "demo": lambda: source_demo(queue)}[args.source]()
        app["tasks"] = [asyncio.create_task(src), asyncio.create_task(pipeline(queue, classifier))]

    app = web.Application()
    app.router.add_get("/health", health)
    app.router.add_get("/ws", ws_handler)
    app.router.add_get("/city", city_handler)
    app.on_startup.append(start)
    ip = lan_ip()
    print(f"""
  NULL SPACE agent
  source  {args.source}{' on ' + args.iface if args.source == 'tshark' else ''}
  claude  {classifier.status}
  enter   {ip}:{args.port}   in the Vision Pro console (simulator: 127.0.0.1:{args.port})
""")
    web.run_app(app, host="0.0.0.0", port=args.port, print=None)


if __name__ == "__main__":
    main()
