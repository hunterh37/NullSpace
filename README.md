# NULL SPACE

Security, made visible. A black-and-white visionOS app with four immersive rooms, built for Sundai Hack 154 (AI, Security & Privacy).

| Room | What you see |
|---|---|
| **01 Packet Sky** | Every connection leaving your machine as an arc from your desk across a globe. Trackers burn white and pulse, ordinary traffic is thin grey, Pi-hole blocks are dashed and their packets die halfway. Pinch an endpoint for a plain-English explanation. |
| **02 Vuln City** | A GitHub repo as a skyline: one building per file, height = lines of code. Vulnerable files glow (brighter = worse) with light beams; arches carry tainted data from source to sink. Table or street scale. |
| **03 Lattice Room** | Stand inside a 3-D lattice. Flip between the private (short) and public (long, skewed) basis and watch Babai rounding recover the secret or miss it. This is the intuition behind ML-KEM / post-quantum crypto. |
| **04 Quantum Lab** | A guided 15-step course from one qubit to post-quantum lattices. Each step draws one idea in 3-D (Bloch sphere, interferometer, entangled pair, Grover, period finding, lattice reduction, LWE on a torus), gives you one thing to try with a slider or two, and unlocks the takeaway when you do it. Press NEXT to advance. |

## Run

```bash
# 1. Agent on your Mac (live traffic + repo scanning)
cd agent
python3 -m venv .venv && .venv/bin/pip install -r requirements.txt
ant auth login            # or export ANTHROPIC_API_KEY=…  (optional: enables Claude labels + code review)
.venv/bin/python server.py                    # live sockets via lsof, no root
.venv/bin/python server.py --source tshark    # real domain names via DNS/SNI (brew install --cask wireshark)
.venv/bin/python server.py --source demo      # canned evening of home traffic

# 2. App
xcodegen generate && open NullSpace.xcodeproj   # run on Vision Pro or the simulator
```

In the console, set **Agent** to the `host:port` the agent prints (`127.0.0.1:8787` in the simulator, your Mac's LAN IP on device). With no agent, Packet Sky falls back to a demo feed after 3 seconds and Vuln City ships with a DVWA scan, so the demo never goes blank.

Launch straight into a room: `xcrun simctl launch booted org.dicyaninlabs.nullspace -enter sky|city|lattice|quantum`. Add `-lesson 8` to open the Quantum Lab at a given step.

## How it works

- `agent/server.py`: an aiohttp server. `/ws` streams flows, and `/city?repo=owner/name` clones and scans. It geolocates IPs with ip-api.com.
- `agent/classify.py`: labels endpoints with Claude (`claude-opus-5-5`, structured output, server-side refusal fallback). Without credentials it falls back to a tracker list.
- `agent/analyze.py`: runs regex and taint heuristics over every file. Claude then reads the ~24 riskiest files in full, replaces their findings, and traces cross-file flows.
- The app is SwiftUI plus RealityKit. All geometry is generated: tubes, rings and points are merged into single meshes, and a small `MotionSystem` drives pulses, packets and spin.

Capture only devices you own.
