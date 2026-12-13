import SwiftUI

enum Mode: String, CaseIterable, Identifiable {
    case sky, city, lattice, quantum
    var id: String { rawValue }

    var index: String {
        switch self { case .sky: "01"; case .city: "02"; case .lattice: "03"; case .quantum: "04" }
    }
    var title: String {
        switch self { case .sky: "PACKET SKY"; case .city: "VULN CITY"; case .lattice: "LATTICE ROOM"; case .quantum: "QUANTUM LAB" }
    }
    var tagline: String {
        switch self {
        case .sky: "Every connection leaving your room, drawn across the planet."
        case .city: "A codebase as a skyline. Vulnerabilities burn white."
        case .lattice: "Stand inside the math that survives quantum computers."
        case .quantum: "How quantum computers break encryption, and the math that survives."
        }
    }
    var symbol: String {
        switch self { case .sky: "globe"; case .city: "building.2"; case .lattice: "circle.grid.cross"; case .quantum: "atom" }
    }
}

@Observable
@MainActor
final class AppModel {
    var selected: Mode = .sky
    var active: Mode?
    var transitioning = false
    var void = true {
        didSet { style = void ? .full : .mixed }
    }
    var style: any ImmersionStyle = .full

    var agentHost: String = UserDefaults.standard.string(forKey: "agentHost") ?? "127.0.0.1:8787" {
        didSet { UserDefaults.standard.set(agentHost, forKey: "agentHost") }
    }

    let sky = PacketSkyModel()
    let city = CityModel()
    let lattice = LatticeModel()
    let quantum = QuantumModel()
}
