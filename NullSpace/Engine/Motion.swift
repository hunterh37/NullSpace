import RealityKit
import simd

/// Moves an entity along a polyline, looping.
struct TravelComponent: Component {
    var path: [SIMD3<Float>]
    var speed: Float          // path-fractions per second
    var t: Float = 0
    var stops: [Float] = []   // path-fractions where the traveller pauses
    var hold: Float = 0       // seconds left in the current pause
}

/// Breathing scale, used for "hot" objects (risky flows, critical vulns, the target point).
struct PulseComponent: Component {
    var base: SIMD3<Float> = .one
    var amount: Float = 0.25
    var rate: Float = 2.5
    var phase: Float = 0
}

/// Constant rotation about an axis.
struct SpinComponent: Component {
    var axis: SIMD3<Float> = [0, 1, 0]
    var speed: Float = 0.05     // radians per second
}

final class MotionSystem: System {
    private static let travel = EntityQuery(where: .has(TravelComponent.self))
    private static let pulse = EntityQuery(where: .has(PulseComponent.self))
    private static let spin = EntityQuery(where: .has(SpinComponent.self))
    private var clock: Float = 0

    init(scene: Scene) {}

    static func register() {
        TravelComponent.registerComponent()
        PulseComponent.registerComponent()
        SpinComponent.registerComponent()
        MotionSystem.registerSystem()
    }

    func update(context: SceneUpdateContext) {
        let dt = Float(context.deltaTime)
        clock += dt

        for e in context.entities(matching: Self.travel, updatingSystemWhen: .rendering) {
            guard var c = e.components[TravelComponent.self], c.path.count > 1 else { continue }
            if c.hold > 0 {
                c.hold -= dt
                e.components.set(c)
                continue
            }
            var next = c.t + dt * c.speed
            if let stop = c.stops.first(where: { c.t < $0 && next >= $0 }) {
                next = stop
                c.hold = 0.6
            }
            c.t = next.truncatingRemainder(dividingBy: 1)
            let f = c.t * Float(c.path.count - 1)
            let i = min(Int(f), c.path.count - 2)
            e.position = simd_mix(c.path[i], c.path[i + 1], SIMD3(repeating: f - Float(i)))
            e.components.set(c)
        }

        for e in context.entities(matching: Self.pulse, updatingSystemWhen: .rendering) {
            guard let c = e.components[PulseComponent.self] else { continue }
            e.scale = c.base * (1 + c.amount * sin(clock * c.rate + c.phase))
        }

        for e in context.entities(matching: Self.spin, updatingSystemWhen: .rendering) {
            guard let c = e.components[SpinComponent.self] else { continue }
            e.orientation = simd_quatf(angle: c.speed * dt, axis: c.axis) * e.orientation
        }
    }
}
