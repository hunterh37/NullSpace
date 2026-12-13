import SwiftUI

/// Left-hand HUD floating beside the globe.
struct SkyHUD: View {
    let sky: PacketSkyModel

    var body: some View {
        VStack(alignment: .leading, spacing: 22) {
            HStack {
                Text("PACKET SKY").font(.mono(20, .bold)).tracking(4)
                Spacer()
                Text(sky.source == .live ? "● LIVE" : "○ DEMO").font(.mono(12, .semibold)).tracking(1.5)
            }
            HStack(spacing: 26) {
                ScoreRing(score: sky.privacyScore).frame(width: 118, height: 118)
                VStack(alignment: .leading, spacing: 14) {
                    Stat(value: "\(sky.total)", label: "ENDPOINTS")
                    Stat(value: "\(sky.risky)", label: "WATCHING YOU")
                }
            }
            HStack(spacing: 26) {
                Stat(value: "\(sky.blocked)", label: "BLOCKED")
                Stat(value: "\(sky.companies)", label: "COMPANIES")
            }
            Hairline()
            VStack(alignment: .leading, spacing: 10) {
                legend(line: 3, dashed: false, white: 1, text: "tracker · ads · invasive analytics")
                legend(line: 1, dashed: false, white: 0.55, text: "ordinary traffic")
                legend(line: 2, dashed: true, white: 0.6, text: "blocked by Pi-hole")
            }
            Text("pinch an endpoint · drag the globe")
                .font(.mono(11)).foregroundStyle(.white.opacity(0.4))
            Hairline()
            HStack(spacing: 10) {
                Button(sky.paused ? "RESUME" : "PAUSE") { sky.paused.toggle() }.buttonStyle(MonoButton())
                Button("CLEAR") { sky.clear() }.buttonStyle(MonoButton())
                Spacer()
                ExitButton()
            }
        }
        .padding(30)
        .frame(width: 400)
        .foregroundStyle(.white)
        .panel()
    }

    private func legend(line: CGFloat, dashed: Bool, white: Double, text: String) -> some View {
        HStack(spacing: 14) {
            Path { p in p.move(to: .init(x: 0, y: 6)); p.addLine(to: .init(x: 36, y: 6)) }
                .stroke(Color(white: white), style: StrokeStyle(lineWidth: line, dash: dashed ? [5, 4] : []))
                .frame(width: 36, height: 12)
            Text(text).font(.mono(12)).foregroundStyle(.white.opacity(0.75))
        }
    }
}

struct ScoreRing: View {
    let score: Int
    var body: some View {
        ZStack {
            Circle().stroke(Color.white.opacity(0.12), lineWidth: 6)
            Circle()
                .trim(from: 0, to: CGFloat(score) / 100)
                .stroke(Color.white, style: StrokeStyle(lineWidth: 6, lineCap: .butt))
                .rotationEffect(.degrees(-90))
                .animation(.easeOut(duration: 0.6), value: score)
            VStack(spacing: 2) {
                Text("\(score)").font(.mono(34, .light)).monospacedDigit()
                Text("PRIVACY").font(.mono(9, .semibold)).tracking(1.5).opacity(0.5)
            }
        }
    }
}

/// Right-hand panel: what the selected endpoint is, in plain English.
struct SkyInspector: View {
    let sky: PacketSkyModel

    var body: some View {
        Group {
            if let f = sky.selected {
                VStack(alignment: .leading, spacing: 18) {
                    HStack {
                        Caption(f.isBlocked ? "Blocked" : (f.risk >= 2 ? "Watching you" : "Endpoint"))
                        Spacer()
                        Button { sky.selectedID = nil } label: { Image(systemName: "xmark") }
                            .buttonStyle(.plain).font(.system(size: 16, weight: .light))
                    }
                    Text(f.domain).font(.mono(22, .semibold)).lineLimit(2).minimumScaleFactor(0.6)
                    HStack(spacing: 10) {
                        Text(f.process ?? "unknown process")
                        Image(systemName: "arrow.right").font(.system(size: 12))
                        Text(f.company ?? f.org ?? "unknown")
                    }
                    .font(.mono(14)).foregroundStyle(.white.opacity(0.75))
                    Hairline()
                    row("PLACE", f.place.isEmpty ? "—" : f.place)
                    row("ROUTE", routeSummary(f))
                    row("CATEGORY", f.category.uppercased())
                    row("RISK", String(repeating: "■", count: f.risk) + String(repeating: "□", count: 3 - f.risk))
                    row("SEEN", "\(f.count)×")
                    if let ip = f.ip { row("ADDRESS", ip) }
                    if let explain = f.explain {
                        Hairline()
                        Text(explain).font(.mono(14)).lineSpacing(4).foregroundStyle(.white.opacity(0.9))
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .padding(30)
                .frame(width: 420, alignment: .leading)
                .foregroundStyle(.white)
                .panel()
                .transition(.opacity)
            } else {
                Color.clear.frame(width: 420, height: 10)
            }
        }
        .animation(.easeInOut(duration: 0.2), value: sky.selectedID)
    }

    private func routeSummary(_ f: Flow) -> String {
        let km = Route.distanceKm(lat1: sky.origin.lat, lon1: sky.origin.lon, lat2: f.lat, lon2: f.lon)
        let n = f.isBlocked ? 0 : Route.decisionCount(km: km)
        let distance = "\(Int(km)) km"
        return n == 0 ? distance : "\(distance) · \(n) choice\(n == 1 ? "" : "s") (illustration)"
    }

    private func row(_ k: String, _ v: String) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Text(k).font(.mono(10, .semibold)).tracking(1.5).foregroundStyle(.white.opacity(0.45)).frame(width: 90, alignment: .leading)
            Text(v).font(.mono(14))
        }
    }
}

/// Console controls for Packet Sky.
struct SkyControls: View {
    let sky: PacketSkyModel

    var body: some View {
        HStack(alignment: .top, spacing: 40) {
            VStack(alignment: .leading, spacing: 26) {
                HStack(spacing: 36) {
                    Stat(value: "\(sky.total)", label: "ENDPOINTS")
                    Stat(value: "\(sky.risky)", label: "WATCHING YOU")
                    Stat(value: "\(sky.blocked)", label: "BLOCKED")
                    Stat(value: "\(sky.privacyScore)", label: "PRIVACY SCORE")
                }
                Text("The agent on your Mac reads DNS and live sockets, geolocates each server, and asks Claude what it is. Every arc starts at your desk.")
                    .font(.mono(13)).lineSpacing(4).foregroundStyle(.white.opacity(0.6))
                    .frame(maxWidth: 560, alignment: .leading)
                HStack(spacing: 12) {
                    Button(sky.paused ? "RESUME" : "PAUSE") { sky.paused.toggle() }.buttonStyle(MonoButton())
                    Button("CLEAR") { sky.clear() }.buttonStyle(MonoButton())
                    Button("DEMO FEED") { sky.useDemo() }.buttonStyle(MonoButton())
                }
            }
            VStack(alignment: .leading, spacing: 10) {
                Caption("Latest")
                ForEach(sky.order.suffix(8).reversed(), id: \.self) { id in
                    if let f = sky.flows[id] {
                        Button { sky.selectedID = id } label: {
                            HStack {
                                Text(f.risk >= 2 ? "■" : "□").font(.mono(11))
                                Text(f.domain).font(.mono(12)).lineLimit(1)
                                Spacer()
                                if f.isBlocked { Text("BLK").font(.mono(10, .bold)).opacity(0.6) }
                            }
                            .opacity(f.risk >= 2 ? 1 : 0.55)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .frame(width: 270)
        }
    }
}
