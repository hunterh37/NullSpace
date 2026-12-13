"""Endpoint labelling: Claude when available, a tracker list otherwise."""
from __future__ import annotations

import asyncio
from typing import Literal

from pydantic import BaseModel

MODEL = "claude-opus-5-5"

TRACKERS = {
    # substring: (category, risk, company)
    "google-analytics": ("analytics", 3, "Google"), "doubleclick": ("ads", 3, "Google"),
    "googlesyndication": ("ads", 3, "Google"), "googletagmanager": ("tracker", 2, "Google"),
    "app-measurement": ("analytics", 3, "Google"), "crashlytics": ("system", 1, "Google"),
    "facebook": ("social", 3, "Meta"), "fbcdn": ("social", 1, "Meta"), "instagram": ("social", 2, "Meta"),
    "tiktok": ("tracker", 3, "ByteDance"), "byteoversea": ("tracker", 3, "ByteDance"),
    "hotjar": ("tracker", 3, "Hotjar"), "fullstory": ("tracker", 3, "FullStory"),
    "mixpanel": ("analytics", 2, "Mixpanel"), "segment": ("analytics", 2, "Segment"),
    "amplitude": ("analytics", 2, "Amplitude"), "adjust": ("tracker", 3, "Adjust"),
    "branch.io": ("tracker", 2, "Branch"), "adnxs": ("ads", 3, "Xandr"), "criteo": ("ads", 3, "Criteo"),
    "scorecardresearch": ("tracker", 3, "Comscore"), "quantserve": ("tracker", 3, "Quantcast"),
    "taboola": ("ads", 3, "Taboola"), "outbrain": ("ads", 3, "Outbrain"), "hubspot": ("tracker", 2, "HubSpot"),
    "ads.linkedin": ("ads", 3, "LinkedIn"), "bat.bing": ("ads", 2, "Microsoft"), "snapchat": ("tracker", 3, "Snap"),
    "sentry": ("system", 1, "Sentry"), "datadoghq": ("system", 1, "Datadog"), "newrelic": ("system", 1, "New Relic"),
    "icloud": ("cloud", 0, "Apple"), "apple.com": ("system", 0, "Apple"), "github": ("cloud", 0, "GitHub"),
    "anthropic": ("cloud", 0, "Anthropic"), "cloudfront": ("cdn", 0, "Amazon"), "akamai": ("cdn", 0, "Akamai"),
    "1e100.net": ("cloud", 1, "Google"), "amazonaws": ("cloud", 0, "Amazon"),
}


def parse(client, prompt: str, schema, effort: str, max_tokens: int):
    """Structured call with server-side refusal fallback; plain call if the SDK predates it."""
    kwargs = dict(model=MODEL, max_tokens=max_tokens, output_config={"effort": effort},
                  messages=[{"role": "user", "content": prompt}], output_format=schema)
    try:
        return client.beta.messages.parse(betas=["server-side-fallback-2026-07-01"], fallbacks="default", **kwargs)
    except (TypeError, AttributeError):
        return client.messages.parse(**kwargs)


class Label(BaseModel):
    category: Literal["tracker", "ads", "analytics", "social", "cdn", "cloud", "system", "unknown"]
    risk: int  # 0 benign … 3 invasive
    company: str
    explain: str


class Labels(BaseModel):
    labels: list[Label]


def heuristic(item: dict) -> dict:
    hay = f"{item.get('domain') or ''} {item.get('org') or ''}".lower()
    for key, (cat, risk, co) in TRACKERS.items():
        if key in hay:
            return {"category": cat, "risk": risk, "company": co, "explain": None, "blocked": False}
    return {"category": "unknown", "risk": 0, "company": item.get("org"), "explain": None, "blocked": False}


class Classifier:
    def __init__(self) -> None:
        self.client = None
        try:
            import anthropic
            self.client = anthropic.Anthropic()
            self.status = f"{MODEL} (labels endpoints)"
        except Exception as e:  # noqa: BLE001
            self.status = f"off ({type(e).__name__}); using tracker list. Run `ant auth login` or set ANTHROPIC_API_KEY"

    async def classify(self, items: list[dict]) -> list[dict]:
        base = [heuristic(i) for i in items]
        if not self.client:
            return base
        try:
            return await asyncio.to_thread(self._claude, items, base)
        except Exception as e:  # noqa: BLE001
            print("claude unavailable, tracker list only from now on:", str(e)[:120])
            self.client = None
            return base

    def _claude(self, items: list[dict], base: list[dict]) -> list[dict]:
        lines = "\n".join(
            f"{n}. domain={i.get('domain')} ip={i.get('ip')} org={i.get('org')} process={i.get('process')}"
            for n, i in enumerate(items, 1))
        prompt = (
            "You label network endpoints for a privacy visualisation shown to the device owner. "
            "For each endpoint below, in order, give: category; risk 0-3 (0 expected first-party traffic, "
            "1 mostly harmless telemetry, 2 behavioural analytics, 3 cross-site tracking, ad auctions, "
            "fingerprinting or session replay); the company that ultimately receives the data; and one plain-English "
            "sentence (max 25 words) telling the owner what this connection is likely sending about them. "
            "Be concrete, not alarmist. Return exactly one label per endpoint.\n\n" + lines)
        resp = parse(self.client, prompt, Labels, effort="low", max_tokens=4000)
        if resp.stop_reason == "refusal" or not resp.parsed_output:
            return base
        out = []
        for b, lab in zip(base, resp.parsed_output.labels + [None] * len(base)):
            if lab is None:
                out.append(b)
                continue
            out.append({"category": lab.category, "risk": max(0, min(3, lab.risk)),
                        "company": lab.company, "explain": lab.explain, "blocked": False})
        return out
