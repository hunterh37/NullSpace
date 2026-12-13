import RealityKit
import simd
import UIKit

// MARK: - Monochrome materials

enum Mono {
    /// Flat, unlit grayscale. `white` 0 = black, 1 = white.
    static func unlit(_ white: CGFloat, alpha: Float = 1) -> UnlitMaterial {
        var m = UnlitMaterial(color: UIColor(white: white, alpha: 1))
        if alpha < 1 { m.blending = .transparent(opacity: .init(floatLiteral: alpha)) }
        m.faceCulling = .none
        return m
    }

    /// Lit grayscale for solid volumes (buildings) so faces read in 3D.
    static func solid(_ white: CGFloat) -> SimpleMaterial {
        SimpleMaterial(color: UIColor(white: white, alpha: 1), roughness: 0.9, isMetallic: false)
    }
}

// MARK: - Spherical helpers

enum Geo {
    /// Latitude/longitude in degrees → point on a sphere (y up, lon 0 faces +z).
    static func point(lat: Double, lon: Double, radius: Float) -> SIMD3<Float> {
        let la = Float(lat * .pi / 180), lo = Float(lon * .pi / 180)
        return SIMD3(radius * cos(la) * sin(lo), radius * sin(la), radius * cos(la) * cos(lo))
    }

    /// Great-circle arc lifted off the surface, higher for longer hops.
    static func arc(from a: SIMD3<Float>, to b: SIMD3<Float>, radius: Float, lift: Float, segments: Int = 48) -> [SIMD3<Float>] {
        let ua = simd_normalize(a)
        var ub = simd_normalize(b)
        // Near-antipodal endpoints make slerp blow up; nudge so a great circle exists.
        if simd_dot(ua, ub) < -0.995 { ub = simd_normalize(ub + SIMD3<Float>(0, 0.15, 0.05)) }
        let omega = acos(simd_clamp(simd_dot(ua, ub), -1, 1))
        let height = lift * max(0.28, omega / .pi)
        return (0...segments).map { i in
            let t = Float(i) / Float(segments)
            var dir: SIMD3<Float>
            if omega < 1e-4 { dir = ua } else {
                dir = (sin((1 - t) * omega) * ua + sin(t * omega) * ub) / sin(omega)
            }
            return simd_normalize(dir) * (radius * (1 + height * sin(.pi * t)))
        }
    }

    /// Quadratic arch between two points, peaking `height` above the higher end.
    static func arch(from a: SIMD3<Float>, to b: SIMD3<Float>, height: Float, segments: Int = 32) -> [SIMD3<Float>] {
        var mid = (a + b) / 2
        mid.y = max(a.y, b.y) + height
        return (0...segments).map { i in
            let t = Float(i) / Float(segments)
            let p0 = simd_mix(a, mid, SIMD3(repeating: t))
            let p1 = simd_mix(mid, b, SIMD3(repeating: t))
            return simd_mix(p0, p1, SIMD3(repeating: t))
        }
    }
}

// MARK: - Mesh builder (tubes, octahedra, merged into one draw call)

struct MeshBuilder {
    var positions: [SIMD3<Float>] = []
    var normals: [SIMD3<Float>] = []
    var indices: [UInt32] = []

    var isEmpty: Bool { indices.isEmpty }

    private static func perpendicular(_ v: SIMD3<Float>) -> SIMD3<Float> {
        let axis: SIMD3<Float> = abs(v.y) < 0.9 ? [0, 1, 0] : [1, 0, 0]
        return simd_normalize(simd_cross(v, axis))
    }

    /// A round tube following a polyline (parallel-transported frame, no twisting).
    mutating func addTube(_ pts: [SIMD3<Float>], radius: Float, sides: Int = 6) {
        guard pts.count >= 2 else { return }
        let base = UInt32(positions.count)
        var prevN = Self.perpendicular(simd_normalize(pts[1] - pts[0] + 1e-9))
        for i in 0..<pts.count {
            let fwd = pts[min(i + 1, pts.count - 1)] - pts[max(i - 1, 0)]
            let t = simd_length(fwd) > 1e-9 ? simd_normalize(fwd) : SIMD3<Float>(0, 1, 0)
            var n = prevN - simd_dot(prevN, t) * t
            n = simd_length(n) < 1e-5 ? Self.perpendicular(t) : simd_normalize(n)
            prevN = n
            let bn = simd_cross(t, n)
            for s in 0..<sides {
                let a = Float(s) / Float(sides) * 2 * .pi
                let d = cos(a) * n + sin(a) * bn
                positions.append(pts[i] + d * radius)
                normals.append(d)
            }
        }
        let S = UInt32(sides)
        for i in 0..<UInt32(pts.count - 1) {
            for s in 0..<S {
                let a = base + i * S + s
                let b = base + i * S + (s + 1) % S
                indices += [a, a + S, b, b, a + S, b + S]
            }
        }
    }

    /// Dashed tube: alternating on/off runs of `run` points.
    mutating func addDashedTube(_ pts: [SIMD3<Float>], radius: Float, run: Int = 3) {
        var i = 0
        while i < pts.count - 1 {
            addTube(Array(pts[i...min(i + run, pts.count - 1)]), radius: radius, sides: 5)
            i += run * 2
        }
    }

    /// Straight segment.
    mutating func addLine(_ a: SIMD3<Float>, _ b: SIMD3<Float>, radius: Float) {
        addTube([a, b], radius: radius, sides: 5)
    }

    /// Tiny octahedron — the cheapest "point" that still reads as a point.
    mutating func addPoint(_ c: SIMD3<Float>, size r: Float) {
        let base = UInt32(positions.count)
        let v: [SIMD3<Float>] = [[r, 0, 0], [-r, 0, 0], [0, r, 0], [0, -r, 0], [0, 0, r], [0, 0, -r]]
        for p in v { positions.append(c + p); normals.append(simd_normalize(p)) }
        let f: [UInt32] = [0, 2, 4, 2, 1, 4, 1, 3, 4, 3, 0, 4, 2, 0, 5, 1, 2, 5, 3, 1, 5, 0, 3, 5]
        indices += f.map { $0 + base }
    }

    func build() -> MeshResource? {
        guard !isEmpty else { return nil }
        var d = MeshDescriptor(name: "nullspace")
        d.positions = MeshBuffers.Positions(positions)
        d.normals = MeshBuffers.Normals(normals)
        d.primitives = .triangles(indices)
        return try? MeshResource.generate(from: [d])
    }

    func entity(_ material: some RealityKit.Material) -> ModelEntity {
        guard let mesh = build() else { return ModelEntity() }
        return ModelEntity(mesh: mesh, materials: [material])
    }
}

// MARK: - Text

enum Label3D {
    /// Centered monospaced 3D text. `size` is cap height in meters.
    static func make(_ text: String, size: Float, white: CGFloat = 1, weight: UIFont.Weight = .medium) -> Entity {
        let mesh = MeshResource.generateText(
            text,
            extrusionDepth: 0.0004,
            font: .monospacedSystemFont(ofSize: CGFloat(size), weight: weight),
            containerFrame: .zero,
            alignment: .center,
            lineBreakMode: .byTruncatingTail)
        let model = ModelEntity(mesh: mesh, materials: [Mono.unlit(white)])
        let b = mesh.bounds
        model.position = [-b.center.x, -b.center.y, 0]
        let holder = Entity()
        holder.addChild(model)
        return holder
    }
}

// MARK: - Entity helpers

extension Entity {
    /// Walks up the hierarchy to find the first ancestor whose name has `prefix`.
    func ancestor(named prefix: String) -> Entity? {
        var e: Entity? = self
        while let cur = e {
            if cur.name.hasPrefix(prefix) { return cur }
            e = cur.parent
        }
        return nil
    }

    func makeTappable(radius: Float) {
        components.set(CollisionComponent(shapes: [.generateSphere(radius: radius)]))
        components.set(InputTargetComponent())
        components.set(HoverEffectComponent())
    }
}

extension Entity {
    /// Yaws the entity so its +z faces a viewer standing at the world origin.
    func faceViewer() {
        let p = position(relativeTo: nil)
        orientation = simd_quatf(angle: atan2(-p.x, -p.z), axis: [0, 1, 0])
    }
}

extension MeshBuilder {
    /// Circle in the XY plane.
    mutating func addRing(radius r: Float, thickness: Float, segments: Int = 48, center: SIMD3<Float> = .zero) {
        let pts = (0...segments).map { i -> SIMD3<Float> in
            let a = Float(i) / Float(segments) * 2 * .pi
            return center + SIMD3(cos(a) * r, sin(a) * r, 0)
        }
        addTube(pts, radius: thickness, sides: 4)
    }
}
