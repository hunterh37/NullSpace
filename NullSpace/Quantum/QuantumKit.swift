import RealityKit
import simd
import UIKit

extension MeshBuilder {
    /// Axis-aligned box. Pass `axis` (0 = x, 1 = y, 2 = z) to add only the two faces facing that way.
    mutating func addBox(min a: SIMD3<Float>, max b: SIMD3<Float>, axis only: Int? = nil) {
        let c = (a + b) / 2, h = (b - a) / 2
        let axes: [SIMD3<Float>] = [[1, 0, 0], [0, 1, 0], [0, 0, 1]]
        let quad: [(Float, Float)] = [(-1, -1), (1, -1), (1, 1), (-1, 1)]
        for i in 0..<3 where only == nil || only == i {
            let u = axes[(i + 1) % 3], w = axes[(i + 2) % 3]
            for s: Float in [-1, 1] {
                let n = axes[i] * s
                let base = UInt32(positions.count)
                for (du, dw) in quad {
                    positions.append(c + h * (n + u * du + w * dw))
                    normals.append(n)
                }
                indices += s > 0
                    ? [base, base + 1, base + 2, base, base + 2, base + 3]
                    : [base, base + 2, base + 1, base, base + 3, base + 2]
            }
        }
    }
}

/// A drawing pass. Lines, dots and boxes are batched into one mesh per shade;
/// arrow heads, spheres and text are small entities. Call `finish()` to commit.
@MainActor
final class Ink {
    let parent: Entity
    private var flat: [Int: MeshBuilder] = [:]

    private static var textCache: [String: MeshResource] = [:]
    private static let cone = MeshResource.generateCone(height: 1, radius: 1)
    private static let ball = MeshResource.generateSphere(radius: 1)

    init(_ parent: Entity) { self.parent = parent }

    private func key(_ white: CGFloat) -> Int { Int((white * 100).rounded()) }

    func line(_ a: SIMD3<Float>, _ b: SIMD3<Float>, r: Float = 0.0012, white: CGFloat = 1) {
        guard simd_distance(a, b) > 1e-5 else { return }
        flat[key(white), default: MeshBuilder()].addLine(a, b, radius: r)
    }

    func tube(_ pts: [SIMD3<Float>], r: Float = 0.0012, white: CGFloat = 1, sides: Int = 5) {
        flat[key(white), default: MeshBuilder()].addTube(pts, radius: r, sides: sides)
    }

    func dash(_ a: SIMD3<Float>, _ b: SIMD3<Float>, r: Float = 0.001, white: CGFloat = 0.6, pieces: Int = 0) {
        let n = pieces > 0 ? pieces : max(4, Int(simd_distance(a, b) / 0.012))
        let pts = (0...n).map { simd_mix(a, b, SIMD3(repeating: Float($0) / Float(n))) }
        flat[key(white), default: MeshBuilder()].addDashedTube(pts, radius: r, run: 1)
    }

    func dot(_ p: SIMD3<Float>, size: Float = 0.006, white: CGFloat = 1) {
        flat[key(white), default: MeshBuilder()].addPoint(p, size: size)
    }

    /// Circle spanned by the unit vectors `u` and `w`. `from`/`to` are fractions of a full turn.
    func circle(_ c: SIMD3<Float>, _ radius: Float, _ u: SIMD3<Float>, _ w: SIMD3<Float>,
                r: Float = 0.001, white: CGFloat = 0.5, from: Float = 0, to: Float = 1) {
        let n = max(6, Int(64 * abs(to - from)))
        let pts = (0...n).map { i -> SIMD3<Float> in
            let a = (from + (to - from) * Float(i) / Float(n)) * 2 * .pi
            return c + (u * cos(a) + w * sin(a)) * radius
        }
        tube(pts, r: r, white: white, sides: 4)
    }

    /// Solid box (pillars, towers): bright top, dimmer sides, so it reads as a volume in pure monochrome.
    func box(min a: SIMD3<Float>, max b: SIMD3<Float>, white: CGFloat) {
        for (axis, shade) in [(0, 0.45), (1, 1.0), (2, 0.7)] {
            flat[key(white * shade), default: MeshBuilder()].addBox(min: a, max: b, axis: axis)
        }
    }

    /// Wireframe box.
    func frame(min a: SIMD3<Float>, max b: SIMD3<Float>, r: Float = 0.0008, white: CGFloat = 0.4) {
        let x = [a.x, b.x], y = [a.y, b.y], z = [a.z, b.z]
        for i in 0..<2 { for j in 0..<2 {
            line([a.x, y[i], z[j]], [b.x, y[i], z[j]], r: r, white: white)
            line([x[i], a.y, z[j]], [x[i], b.y, z[j]], r: r, white: white)
            line([x[i], y[j], a.z], [x[i], y[j], b.z], r: r, white: white)
        }}
    }

    func sphere(_ p: SIMD3<Float>, r: Float, white: CGFloat = 1, pulse: Bool = false) {
        let e = ModelEntity(mesh: Self.ball, materials: [Mono.unlit(white)])
        e.position = p
        e.scale = SIMD3(repeating: r)
        if pulse { e.components.set(PulseComponent(base: SIMD3(repeating: r), amount: 0.28, rate: 3.2)) }
        parent.addChild(e)
    }

    /// A small sphere that loops along `path` (driven by `MotionSystem`).
    func traveler(_ path: [SIMD3<Float>], speed: Float, r: Float = 0.008) {
        guard let first = path.first else { return }
        let e = ModelEntity(mesh: Self.ball, materials: [Mono.unlit(1)])
        e.scale = SIMD3(repeating: r)
        e.position = first
        e.components.set(TravelComponent(path: path, speed: speed))
        parent.addChild(e)
    }

    func arrow(_ a: SIMD3<Float>, _ b: SIMD3<Float>, r: Float = 0.003, white: CGFloat = 1) {
        let d = b - a
        let len = simd_length(d)
        guard len > 1e-4 else { return }
        let dir = d / len
        let head = min(r * 9, len * 0.45)
        line(a, b - dir * head, r: r, white: white)
        let c = ModelEntity(mesh: Self.cone, materials: [Mono.unlit(white)])
        c.scale = [r * 2.8, head, r * 2.8]
        c.position = b - dir * (head / 2)
        c.orientation = dir.y < -0.9999
            ? simd_quatf(angle: .pi, axis: [1, 0, 0])
            : simd_quatf(from: [0, 1, 0], to: dir)
        parent.addChild(c)
    }

    /// Centered monospaced text facing +z. `size` is roughly cap height in meters.
    func text(_ s: String, _ p: SIMD3<Float>, size: Float = 0.02, white: CGFloat = 1, bold: Bool = false) {
        let k = "\(s)|\(size)|\(bold)"
        let mesh: MeshResource
        if let m = Self.textCache[k] {
            mesh = m
        } else {
            if Self.textCache.count > 600 { Self.textCache.removeAll() }
            mesh = MeshResource.generateText(
                s, extrusionDepth: 0.0004,
                font: .monospacedSystemFont(ofSize: CGFloat(size), weight: bold ? .bold : .medium),
                containerFrame: .zero, alignment: .center, lineBreakMode: .byTruncatingTail)
            Self.textCache[k] = mesh
        }
        let e = ModelEntity(mesh: mesh, materials: [Mono.unlit(white)])
        let b = mesh.bounds
        e.position = p - SIMD3(b.center.x, b.center.y, 0)
        parent.addChild(e)
    }

    func finish() {
        for (k, b) in flat { parent.addChild(b.entity(Mono.unlit(CGFloat(k) / 100))) }
        flat = [:]
    }
}
