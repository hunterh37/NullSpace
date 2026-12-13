import SwiftUI
import RealityKit

struct LatticeRoomView: View {
    @Environment(AppModel.self) private var model
    @State private var scene = LatticeScene()

    var body: some View {
        let lattice = model.lattice
        RealityView { content, attachments in
            content.add(scene.world)
            if let hud = attachments.entity(for: "hud") {
                hud.position = [-0.55, 1.2, -0.7]
                scene.world.addChild(hud)
                hud.faceViewer()
            }
            scene.sync(lattice)
        } update: { _, _ in
            _ = lattice.revision
            scene.sync(lattice)
        } attachments: {
            Attachment(id: "hud") { LatticeHUD(lattice: lattice) }
        }
        .returnsToConsole(.lattice)
    }
}

@MainActor
final class LatticeScene {
    let world = Entity()
    let center: SIMD3<Float> = [0, 1.35, -1.15]
    private let root = Entity()
    private var lastRevision = -1
    private var staticBuilt = false

    func sync(_ m: LatticeModel) {
        if !staticBuilt { buildStatic(m) }
        guard lastRevision != m.revision else { return }
        lastRevision = m.revision
        buildDynamic(m)
    }

    /// Points and the faint crystal grid never change: the lattice is the same under both keys.
    private func buildStatic(_ m: LatticeModel) {
        staticBuilt = true
        let lattice = Entity()
        lattice.position = center
        world.addChild(lattice)
        root.position = center
        world.addChild(root)

        let reach: Float = 1.25
        var points = MeshBuilder(), grid = MeshBuilder()
        let cols = [m.good.columns.0, m.good.columns.1, m.good.columns.2]
        for i in -7...7 { for j in -7...7 { for k in -7...7 {
            let p = m.good * SIMD3<Float>(Float(i), Float(j), Float(k))
            guard simd_length(p) < reach else { continue }
            let fade = 1 - simd_length(p) / reach
            points.addPoint(p, size: 0.0035 + 0.004 * fade)
            for c in cols where simd_length(p + c) < reach {
                grid.addLine(p, p + c, radius: 0.00035)
            }
        }}}
        lattice.addChild(grid.entity(Mono.unlit(0.2)))
        lattice.addChild(points.entity(Mono.unlit(0.75)))

        let origin = ModelEntity(mesh: .generateSphere(radius: 0.008), materials: [Mono.unlit(1)])
        lattice.addChild(origin)
        let o = Label3D.make("0", size: 0.02, white: 0.7)
        o.position = [0, -0.03, 0]
        lattice.addChild(o)
    }

    private func buildDynamic(_ m: LatticeModel) {
        root.children.removeAll()
        let b = m.basis
        let cols = [b.columns.0, b.columns.1, b.columns.2]

        // Basis arrows.
        for (n, v) in cols.enumerated() {
            var shaft = MeshBuilder()
            shaft.addLine(.zero, v * 0.94, radius: 0.0028)
            root.addChild(shaft.entity(Mono.unlit(1)))
            let head = ModelEntity(mesh: .generateCone(height: 0.03, radius: 0.009), materials: [Mono.unlit(1)])
            head.position = v - simd_normalize(v) * 0.015
            head.orientation = simd_quatf(from: [0, 1, 0], to: simd_normalize(v))
            root.addChild(head)
            let label = Label3D.make("b\(n + 1)", size: 0.022)
            label.position = v + simd_normalize(v) * 0.04
            root.addChild(label)
        }

        // Fundamental cell: a cube for the private key, a long sliver for the public one.
        var cell = MeshBuilder()
        let (a, c1, c2) = (cols[0], cols[1], cols[2])
        let corners: [SIMD3<Float>] = [.zero, a, c1, c2, a + c1, a + c2, c1 + c2, a + c1 + c2]
        let edges = [(0, 1), (0, 2), (0, 3), (1, 4), (1, 5), (2, 4), (2, 6), (3, 5), (3, 6), (4, 7), (5, 7), (6, 7)]
        for (i, j) in edges where !(i == 0 && [1, 2, 3].contains(j)) {
            cell.addDashedTube(subdivide(corners[i], corners[j], 24), radius: 0.0011, run: 1)
        }
        root.addChild(cell.entity(Mono.unlit(0.7)))

        // Target = secret + noise. The noise ball shows how far the ciphertext was pushed.
        let t = m.target
        let target = ModelEntity(mesh: .generateSphere(radius: 0.011), materials: [Mono.unlit(1)])
        target.position = t
        target.components.set(PulseComponent(amount: 0.3, rate: 3))
        root.addChild(target)
        var ball = MeshBuilder()
        for axis in 0..<3 {
            let pts = (0...64).map { i -> SIMD3<Float> in
                let ang = Float(i) / 64 * 2 * .pi
                let (x, y) = (cos(ang) * m.noise, sin(ang) * m.noise)
                switch axis {
                case 0: return t + [x, y, 0]
                case 1: return t + [x, 0, y]
                default: return t + [0, x, y]
                }
            }
            ball.addTube(pts, radius: 0.0005, sides: 3)
        }
        root.addChild(ball.entity(Mono.unlit(0.55)))
        let tl = Label3D.make("CIPHERTEXT", size: 0.014)
        tl.position = t + [0, 0.045, 0]
        root.addChild(tl)

        // Babai's guess with the current key.
        let g = m.guess
        let guess = ModelEntity(mesh: .generateBox(size: 0.016), materials: [Mono.unlit(m.recovered ? 1 : 0.6)])
        guess.position = g
        guess.components.set(SpinComponent(axis: simd_normalize([1, 1, 0]), speed: 1.2))
        root.addChild(guess)
        var gl = MeshBuilder()
        if m.recovered { gl.addLine(t, g, radius: 0.0012) } else { gl.addDashedTube(subdivide(t, g, 30), radius: 0.0012, run: 1) }
        root.addChild(gl.entity(Mono.unlit(0.9)))
        let glabel = Label3D.make(m.recovered ? "DECRYPTED" : "WRONG POINT", size: 0.013, white: 0.85)
        glabel.position = g + [0, -0.035, 0]
        root.addChild(glabel)

        // The secret, once revealed.
        if m.reveal {
            var ring = MeshBuilder()
            ring.addRing(radius: 0.028, thickness: 0.0012)
            let r = ring.entity(Mono.unlit(1))
            r.position = m.secret
            r.components.set(SpinComponent(axis: [0, 1, 0], speed: 0.8))
            root.addChild(r)
            var sl = MeshBuilder()
            sl.addLine(t, m.secret, radius: 0.0008)
            root.addChild(sl.entity(Mono.unlit(1, alpha: 0.6)))
            let s = Label3D.make("SECRET", size: 0.014)
            s.position = m.secret + [0, 0.05, 0]
            root.addChild(s)
        }
    }

    private func subdivide(_ a: SIMD3<Float>, _ b: SIMD3<Float>, _ n: Int) -> [SIMD3<Float>] {
        (0...n).map { simd_mix(a, b, SIMD3(repeating: Float($0) / Float(n))) }
    }
}
