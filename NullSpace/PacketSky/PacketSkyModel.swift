import Foundation
import Observation

/// One remote endpoint your devices talked to.
struct Flow: Codable, Identifiable, Hashable {
    var id: String
    var domain: String
    var ip: String?
    var process: String?
    var lat: Double
    var lon: Double
    var city: String?
    var country: String?
    var org: String?
    var category: String = "unknown"   // tracker ads analytics social cdn cloud system unknown
    var risk: Int = 0                  // 0 benign … 3 invasive
    var company: String?
    var explain: String?
    var blocked: Bool? = false
    var count: Int = 1

    var isBlocked: Bool { blocked ?? false }

    init(id: String, domain: String, ip: String?, process: String?, lat: Double, lon: Double,
         city: String?, country: String?, org: String?, category: String, risk: Int,
         company: String?, explain: String?, blocked: Bool?, count: Int = 1) {
        self.id = id; self.domain = domain; self.ip = ip; self.process = process
        self.lat = lat; self.lon = lon; self.city = city; self.country = country; self.org = org
        self.category = category; self.risk = risk; self.company = company; self.explain = explain
        self.blocked = blocked; self.count = count
    }

    /// Tolerant decoding: the agent may omit anything except where it is.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        lat = try c.decode(Double.self, forKey: .lat)
        lon = try c.decode(Double.self, forKey: .lon)
        ip = try c.decodeIfPresent(String.self, forKey: .ip)
        domain = try c.decodeIfPresent(String.self, forKey: .domain) ?? ip ?? "unknown"
        id = try c.decodeIfPresent(String.self, forKey: .id) ?? domain
        process = try c.decodeIfPresent(String.self, forKey: .process)
        city = try c.decodeIfPresent(String.self, forKey: .city)
        country = try c.decodeIfPresent(String.self, forKey: .country)
        org = try c.decodeIfPresent(String.self, forKey: .org)
        category = try c.decodeIfPresent(String.self, forKey: .category) ?? "unknown"
        risk = try c.decodeIfPresent(Int.self, forKey: .risk) ?? 0
        company = try c.decodeIfPresent(String.self, forKey: .company)
        explain = try c.decodeIfPresent(String.self, forKey: .explain)
        blocked = try c.decodeIfPresent(Bool.self, forKey: .blocked)
        count = try c.decodeIfPresent(Int.self, forKey: .count) ?? 1
    }
    var place: String {
        [city, country].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: ", ")
    }
}

/// Illustrative routing: the agent does not measure the real path a packet takes.
enum Route {
    /// Great-circle distance in kilometres (haversine formula).
    static func distanceKm(lat1: Double, lon1: Double, lat2: Double, lon2: Double) -> Double {
        let rad = Double.pi / 180
        let dLat = (lat2 - lat1) * rad, dLon = (lon2 - lon1) * rad
        let a = pow(sin(dLat / 2), 2) + cos(lat1 * rad) * cos(lat2 * rad) * pow(sin(dLon / 2), 2)
        return 2 * 6371 * asin(min(1, sqrt(a)))
    }

    /// Decision points to draw: none under 4,000 km, then roughly one per 3,000 km.
    static func decisionCount(km: Double) -> Int {
        km < 4000 ? 0 : max(1, Int(km / 3000))
    }
}

private struct Envelope: Decodable {
    var type: String
    var flow: Flow?
    var lat: Double?
    var lon: Double?
    var label: String?
}

@Observable
@MainActor
final class PacketSkyModel {
    enum Source: String { case live, demo }

    private(set) var flows: [String: Flow] = [:]
    private(set) var order: [String] = []
    private(set) var revision = 0
    var selectedID: String?
    var source: Source = .demo
    var live = false
    var status = "demo feed"
    var origin = (lat: 42.3601, lon: -71.0942, label: "MIT · CAMBRIDGE")
    var paused = false

    let maxFlows = 140

    private var socket: URLSessionWebSocketTask?
    private var demoTask: Task<Void, Never>?
    private var host = ""

    var selected: Flow? { selectedID.flatMap { flows[$0] } }
    var total: Int { flows.count }
    var risky: Int { flows.values.filter { $0.risk >= 2 }.count }
    var blocked: Int { flows.values.filter(\.isBlocked).count }
    var companies: Int { Set(flows.values.compactMap { $0.company ?? $0.org }).count }

    /// 100 = nothing is watching you. Drops with every invasive endpoint that got through.
    var privacyScore: Int {
        let leak = flows.values.filter { !$0.isBlocked }.reduce(0) { $0 + max(0, $1.risk - 1) * 4 }
        return max(0, 100 - leak)
    }

    // MARK: Lifecycle

    func start(host: String) {
        self.host = host
        connect()
    }

    func useDemo() {
        socket?.cancel(with: .goingAway, reason: nil)
        socket = nil
        live = false
        source = .demo
        status = "demo feed · replaying a captured session"
        startDemo()
    }

    func clear() {
        flows.removeAll(); order.removeAll(); selectedID = nil; revision += 1
    }

    private func connect() {
        socket?.cancel(with: .goingAway, reason: nil)
        guard let url = URL(string: "ws://\(host)/ws") else { useDemo(); return }
        status = "connecting to \(host)…"
        let task = URLSession.shared.webSocketTask(with: url)
        socket = task
        task.resume()
        receive(on: task)
        // If nothing arrives quickly, fall back to the demo so the sky is never empty.
        Task { [weak self] in
            try? await Task.sleep(for: .seconds(3))
            guard let self, !self.live, self.socket === task else { return }
            self.status = "agent unreachable at \(self.host) · demo feed"
            self.source = .demo
            self.startDemo()
        }
    }

    private func receive(on task: URLSessionWebSocketTask) {
        task.receive { [weak self] result in
            Task { @MainActor in
                guard let self, self.socket === task else { return }
                switch result {
                case .success(let message):
                    if case .string(let text) = message { self.handle(text) }
                    self.receive(on: task)
                case .failure:
                    if self.live { self.status = "agent disconnected · demo feed" }
                    self.live = false
                    self.source = .demo
                    self.startDemo()
                }
            }
        }
    }

    private func handle(_ text: String) {
        guard let data = text.data(using: .utf8),
              let env = try? JSONDecoder().decode(Envelope.self, from: data) else { return }
        if !live {
            live = true
            source = .live
            demoTask?.cancel(); demoTask = nil
            clear()
            status = "live · \(host)"
        }
        switch env.type {
        case "hello", "origin":
            if let lat = env.lat, let lon = env.lon { origin = (lat, lon, env.label ?? origin.label) }
            revision += 1
        case "flow":
            if let f = env.flow { upsert(f) }
        default: break
        }
    }

    func upsert(_ f: Flow) {
        guard !paused else { return }
        if var existing = flows[f.id] {
            existing.count += 1
            existing.risk = max(existing.risk, f.risk)
            existing.explain = f.explain ?? existing.explain
            existing.company = f.company ?? existing.company
            existing.category = f.category == "unknown" ? existing.category : f.category
            existing.blocked = f.blocked ?? existing.blocked
            flows[f.id] = existing
        } else {
            flows[f.id] = f
            order.append(f.id)
            while order.count > maxFlows {
                let old = order.removeFirst()
                flows[old] = nil
                if selectedID == old { selectedID = nil }
            }
        }
        revision += 1
    }

    // MARK: Demo

    private func startDemo() {
        guard demoTask == nil else { return }
        demoTask = Task { [weak self] in
            var i = 0
            let deck = DemoTraffic.flows.shuffled()
            while !Task.isCancelled {
                guard let self else { return }
                if !self.live {
                    let f = deck[i % deck.count]
                    self.upsert(f)
                    i += 1
                }
                try? await Task.sleep(for: .milliseconds(i < deck.count ? 450 : 1400))
            }
        }
    }
}
