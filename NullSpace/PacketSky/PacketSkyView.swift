import SwiftUI
import RealityKit

/// The immersive globe: graticule, your origin, and one arc per remote endpoint.
struct PacketSkyView: View {
    @Environment(AppModel.self) private var model
    @State private var scene = SkyScene()

    var body: some View {
        let sky = model.sky
        RealityView { content, attachments in
            scene.build()
            content.add(scene.world)
            if let hud = attachments.entity(for: "hud") {
                hud.position = scene.center + [-0.78, 0.0, 0.3]
                scene.world.addChild(hud)
                hud.faceViewer()
            }
            if let inspector = attachments.entity(for: "inspector") {
                inspector.position = scene.center + [0.78, 0.0, 0.3]
                scene.world.addChild(inspector)
                inspector.faceViewer()
            }
            scene.sync(sky)
        } update: { _, _ in
            _ = sky.revision
            _ = sky.selectedID
            scene.sync(sky)
        } attachments: {
            Attachment(id: "hud") { SkyHUD(sky: sky) }
            Attachment(id: "inspector") { SkyInspector(sky: sky) }
        }
        .gesture(
            SpatialTapGesture().targetedToAnyEntity().onEnded { value in
                if let e = value.entity.ancestor(named: "flow:") {
                    let id = String(e.name.dropFirst(5))
                    sky.selectedID = sky.selectedID == id ? nil : id
                }
            }
        )
        .gesture(
            DragGesture().targetedToAnyEntity().onChanged { value in
                guard value.entity.ancestor(named: "globe") != nil else { return }
                scene.drag(dx: Float(value.translation.width), dy: Float(value.translation.height))
            }.onEnded { _ in scene.endDrag() }
        )
        .returnsToConsole(.sky)
    }
}

@MainActor
final class SkyScene {
    let world = Entity()
    let center: SIMD3<Float> = [0, 1.3, -1.45]
    let radius: Float = 0.42

    private let pivot = Entity()
    private let globe = Entity()
    private let flowsRoot = Entity()
    private let originNode = Entity()
    private let selection = Entity()
    private var built: [String: (risk: Int, blocked: Bool)] = [:]
    private var builtOrigin: (Double, Double)?
    private var yaw: Float = 0, pitch: Float = 0
    private var dragBase: (Float, Float)?
    private var homeLabel: (entity: Entity, anchor: SIMD3<Float>)?

    func build() {
        guard world.children.isEmpty else { return }
        world.addChild(stars())

        pivot.position = center
        world.addChild(pivot)
        globe.name = "globe"
        pivot.addChild(globe)
        globe.components.set(CollisionComponent(shapes: [.generateSphere(radius: radius)]))
        globe.components.set(InputTargetComponent())

        // Solid black core hides the far side so the globe reads as an object, not a cage.
        let core = ModelEntity(mesh: .generateSphere(radius: radius * 0.985), materials: [Mono.unlit(0)])
        globe.addChild(core)

        var grid = MeshBuilder()
        for lat in stride(from: -80.0, through: 80.0, by: 20.0) {
            grid.addTube((0...96).map { Geo.point(lat: lat, lon: Double($0) * 3.75, radius: radius) }, radius: 0.0006, sides: 4)
        }
        for lon in stride(from: 0.0, to: 360.0, by: 20.0) {
            grid.addTube((0...48).map { Geo.point(lat: -90 + Double($0) * 3.75, lon: lon, radius: radius) }, radius: 0.0006, sides: 4)
        }
        globe.addChild(grid.entity(Mono.unlit(0.28)))

        var equator = MeshBuilder()
        equator.addTube((0...128).map { Geo.point(lat: 0, lon: Double($0) * 360 / 128, radius: radius * 1.001) }, radius: 0.0011, sides: 4)
        globe.addChild(equator.entity(Mono.unlit(0.5)))

        globe.addChild(flowsRoot)
        globe.addChild(originNode)

        var ring = MeshBuilder()
        ring.addRing(radius: 0.016, thickness: 0.0009)
        let sel = ring.entity(Mono.unlit(1))
        selection.addChild(sel)
        selection.isEnabled = false
        globe.addChild(selection)
    }

    private func stars() -> Entity {
        var mb = MeshBuilder()
        var rng = SystemRandomNumberGenerator()
        for _ in 0..<700 {
            let u = Float.random(in: -1...1, using: &rng), th = Float.random(in: 0..<(2 * .pi), using: &rng)
            let r = sqrt(1 - u * u)
            mb.addPoint(SIMD3(r * cos(th), u, r * sin(th)) * Float.random(in: 9...14, using: &rng) + [0, 1.4, 0],
                        size: Float.random(in: 0.006...0.018, using: &rng))
        }
        return mb.entity(Mono.unlit(0.55))
    }

    private func faceOrigin(lat: Double, lon: Double) {
        // Turn the globe so the origin sits front and centre, slightly above the equator line of sight.
        yaw = -Float(lon * .pi / 180)
        pitch = Float(lat * .pi / 180) * 0.75
        applyRotation()
    }

    private func applyRotation() {
        globe.orientation = simd_quatf(angle: pitch, axis: [1, 0, 0]) * simd_quatf(angle: yaw, axis: [0, 1, 0])
        // Labels ride the globe but always stand upright, facing you.
        if let (label, anchor) = homeLabel {
            let inv = globe.orientation.inverse
            label.orientation = inv
            label.position = anchor + inv.act([0, 0.035, 0])
        }
    }

    func drag(dx: Float, dy: Float) {
        if dragBase == nil { dragBase = (yaw, pitch) }
        guard let base = dragBase else { return }
        yaw = base.0 + dx * 0.004
        pitch = max(-1.2, min(1.2, base.1 + dy * 0.004))
        applyRotation()
    }

    func endDrag() { dragBase = nil }

    func sync(_ sky: PacketSkyModel) {
        let o = sky.origin
        if builtOrigin == nil || builtOrigin! != (o.lat, o.lon) {
            builtOrigin = (o.lat, o.lon)
            faceOrigin(lat: o.lat, lon: o.lon)
            rebuildOrigin(lat: o.lat, lon: o.lon, label: o.label)
            flowsRoot.children.removeAll()
            built.removeAll()
        }

        let originPoint = Geo.point(lat: o.lat, lon: o.lon, radius: radius)
        let live = Set(sky.order)

        for child in flowsRoot.children.map({ $0 }) where !live.contains(String(child.name.dropFirst(5))) {
            child.removeFromParent()
            built[String(child.name.dropFirst(5))] = nil
        }
        for id in sky.order {
            guard let f = sky.flows[id] else { continue }
            if let b = built[id], b.risk == f.risk, b.blocked == f.isBlocked { continue }
            flowsRoot.children.first(where: { $0.name == "flow:" + id })?.removeFromParent()
            let km = Route.distanceKm(lat1: o.lat, lon1: o.lon, lat2: f.lat, lon2: f.lon)
            let decisions = f.isBlocked ? 0 : Route.decisionCount(km: km)
            flowsRoot.addChild(makeFlow(f, from: originPoint, decisions: decisions))
            built[id] = (f.risk, f.isBlocked)
        }

        if let f = sky.selected {
            let p = Geo.point(lat: f.lat, lon: f.lon, radius: radius * 1.004)
            selection.position = p
            selection.orientation = simd_quatf(from: [0, 0, 1], to: simd_normalize(p))
            selection.isEnabled = true
        } else {
            selection.isEnabled = false
        }
    }

    private func rebuildOrigin(lat: Double, lon: Double, label: String) {
        originNode.children.removeAll()
        let p = Geo.point(lat: lat, lon: lon, radius: radius)
        let n = simd_normalize(p)
        let dot = ModelEntity(mesh: .generateSphere(radius: 0.009), materials: [Mono.unlit(1)])
        dot.position = p
        originNode.addChild(dot)

        // Expanding sonar ring at home.
        var mb = MeshBuilder()
        mb.addRing(radius: 0.022, thickness: 0.0008)
        let ring = mb.entity(Mono.unlit(0.8))
        ring.position = p * 1.002
        ring.orientation = simd_quatf(from: [0, 0, 1], to: n)
        ring.components.set(PulseComponent(amount: 0.45, rate: 2))
        originNode.addChild(ring)

        // Short mast with a label, so you can find yourself.
        var mast = MeshBuilder()
        mast.addLine(p, p + n * 0.07, radius: 0.0007)
        originNode.addChild(mast.entity(Mono.unlit(0.8)))
        let text = Label3D.make(label, size: 0.014)
        originNode.addChild(text)
        homeLabel = (text, p + n * 0.07)
        applyRotation()
    }

    private func makeFlow(_ f: Flow, from origin: SIMD3<Float>, decisions: Int) -> Entity {
        let e = Entity()
        e.name = "flow:" + f.id
        let dest = Geo.point(lat: f.lat, lon: f.lon, radius: radius)
        let path = Geo.arc(from: origin, to: dest, radius: radius, lift: 0.6)
        let hot = f.risk >= 2

        var mb = MeshBuilder()
        if f.isBlocked {
            mb.addDashedTube(path, radius: 0.0011, run: 2)
        } else {
            mb.addTube(path, radius: hot ? 0.0017 : 0.0008, sides: 5)
        }
        e.addChild(mb.entity(Mono.unlit(hot && !f.isBlocked ? 1 : 0.5, alpha: hot ? 1 : 0.75)))

        // Endpoint: sphere = got through, diamond = blocked.
        let node: ModelEntity
        if f.isBlocked {
            node = ModelEntity(mesh: .generateBox(size: 0.009), materials: [Mono.unlit(0.6)])
            node.orientation = simd_quatf(angle: .pi / 4, axis: simd_normalize([1, 1, 0]))
        } else {
            node = ModelEntity(mesh: .generateSphere(radius: hot ? 0.0075 : 0.0045), materials: [Mono.unlit(hot ? 1 : 0.7)])
            if hot { node.components.set(PulseComponent(amount: 0.35, rate: 3, phase: Float.random(in: 0...6))) }
        }
        node.position = dest
        node.makeTappable(radius: 0.022)
        e.addChild(node)

        // A packet in flight. Blocked packets die halfway: they hit the wall.
        let packet = ModelEntity(mesh: .generateSphere(radius: hot ? 0.0032 : 0.0022), materials: [Mono.unlit(1)])
        var route = f.isBlocked ? Array(path.prefix(path.count / 2)) : path
        var stops: [Float] = []
        if decisions > 0 {
            route = Array(path.reversed())   // far-away sender: the packet travels toward you
            stops = (1...decisions).map { Float($0) / Float(decisions + 1) }
            e.addChild(decisionMarkers(on: route, at: stops))
        }
        packet.components.set(TravelComponent(path: route, speed: hot ? 0.45 : 0.25, t: Float.random(in: 0..<1), stops: stops))
        e.addChild(packet)
        return e
    }

    /// At each stop: a ring for the router, and a dashed stub for the path it did not take.
    private func decisionMarkers(on route: [SIMD3<Float>], at stops: [Float]) -> Entity {
        let root = Entity()
        var stubs = MeshBuilder()
        for (n, stop) in stops.enumerated() {
            let x = stop * Float(route.count - 1)
            let i = min(Int(x), route.count - 2)
            let p = simd_mix(route[i], route[i + 1], SIMD3(repeating: x - Float(i)))
            let up = simd_normalize(p)
            let forward = simd_normalize(route[i + 1] - route[i])
            let side = simd_normalize(simd_cross(forward, up)) * (n.isMultiple(of: 2) ? 1 : -1)
            stubs.addDashedTube((0...8).map { p + (side + forward) * (Float($0) * 0.004) }, radius: 0.0006, run: 1)

            var ring = MeshBuilder()
            ring.addRing(radius: 0.008, thickness: 0.0007)
            let node = ring.entity(Mono.unlit(0.9))
            node.position = p
            node.orientation = simd_quatf(from: [0, 0, 1], to: up)
            root.addChild(node)
        }
        root.addChild(stubs.entity(Mono.unlit(0.45)))
        return root
    }
}
