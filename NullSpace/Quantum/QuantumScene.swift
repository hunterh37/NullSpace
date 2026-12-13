import RealityKit
import simd
import SwiftUI

/// Draws the current lesson. `stage` holds scenery that only changes with the lesson;
/// `live` is redrawn on every model revision (sliders, gates, animations).
/// Local space: origin at the scene centre, x right, y up, z towards the viewer.
@MainActor
final class QuantumScene {
    let world = Entity()
    private let root = Entity()
    private let stage = Entity()
    private let live = Entity()
    /// The grabbable arrow tip. Lives outside `live` so a drag survives redraws.
    let grab = ModelEntity(mesh: .generateSphere(radius: 1), materials: [Mono.unlit(1, alpha: 0.18)])
    private var builtKey = ""
    private var builtRevision = -1

    private let ex = SIMD3<Float>(1, 0, 0), ey = SIMD3<Float>(0, 1, 0), ez = SIMD3<Float>(0, 0, 1)
    /// Tips the top of round things towards the viewer so equators read as ellipses.
    private let tilt = simd_quatf(angle: 0.32, axis: [1, 0, 0])

    init() {
        root.position = [0.25, 1.05, -1.25]
        world.addChild(root)
        root.faceViewer()
        root.addChild(stage)
        root.addChild(live)
        grab.name = "qgrab"
        grab.scale = SIMD3(repeating: 0.024)
        // Collision radius is in unscaled units: about 4.5 cm, easy to pinch.
        grab.components.set(CollisionComponent(shapes: [.generateSphere(radius: 1.9)]))
        grab.components.set(InputTargetComponent())
        grab.components.set(HoverEffectComponent())
        grab.isEnabled = false
        root.addChild(grab)
    }

    /// A hand position (in `root` space) → a Bloch direction in physics axes.
    func blochDirection(fromRoot p: SIMD3<Float>) -> SIMD3<Float> {
        let u = tilt.inverse.act(p - bo)
        return [u.x, -u.z, u.y]
    }

    var rootEntity: Entity { root }

    func sync(_ m: QuantumModel) {
        if builtKey != m.stageKey {
            builtKey = m.stageKey
            builtRevision = -1
            stage.children.removeAll()
            let k = Ink(stage)
            buildStage(m, k)
            k.finish()
        }
        guard builtRevision != m.revision else { return }
        builtRevision = m.revision
        grab.isEnabled = m.arrowGrabbable
        if m.arrowGrabbable { grab.position = bo + bl(m.bloch) * bR }
        live.children.removeAll()
        let k = Ink(live)
        buildLive(m, k)
        k.finish()
    }

    private func buildStage(_ m: QuantumModel, _ k: Ink) {
        switch m.lesson {
        case .qubit, .measure, .gates: blochWire(k, at: bo, R: bR, side: false)
        case .phase: blochWire(k, at: bo, R: bR, side: true)
        case .interference: mzStage(m, k)
        case .entangle: pairStage(k)
        case .register, .grover: break
        case .period: periodStage(k)
        case .lattice, .bases, .reduce: latticeStage(m, k)
        case .lwe: torusStage(k)
        case .encrypt: clockStage(k)
        case .survive: k.line([-0.68, towerBase, 0], [0.68, towerBase, 0], r: 0.0008, white: 0.4)
        }
    }

    private func buildLive(_ m: QuantumModel, _ k: Ink) {
        switch m.lesson {
        case .qubit, .measure, .phase, .gates: blochLive(m, k)
        case .interference: mzLive(m, k)
        case .entangle: pairLive(m, k)
        case .register: registerLive(m, k)
        case .grover: groverLive(m, k)
        case .period: periodLive(m, k)
        case .lattice: walkLive(m, k)
        case .bases: basisLive(m.scrambled(m.scramble), k)
        case .reduce: reduceLive(m, k)
        case .lwe: torusLive(m, k)
        case .encrypt: clockLive(m, k)
        case .survive: towersLive(m, k)
        }
    }

    private func percent(_ p: Float) -> String { "\(Int((p * 100).rounded()))%" }

    // MARK: - 01–04 Bloch sphere

    private let bo = SIMD3<Float>(-0.16, 0.02, 0)
    private let bR: Float = 0.27

    /// Physics axes (z up) → scene axes, with the viewing tilt baked in.
    private func bl(_ v: SIMD3<Float>) -> SIMD3<Float> { tilt.act([v.x, v.z, -v.y]) }

    private func blochWire(_ k: Ink, at o: SIMD3<Float>, R: Float, side: Bool) {
        let x = bl(ex), y = bl(ey), z = bl(ez)
        k.circle(o, R, x, y, r: 0.0012, white: 0.55)
        k.circle(o, R, x, z, r: 0.0009, white: 0.3)
        k.circle(o, R, y, z, r: 0.0009, white: 0.3)
        for h: Float in [-0.5, 0.5] {
            k.circle(o + z * (R * h), R * 0.866, x, y, r: 0.0006, white: 0.18)
        }
        k.line(o - z * R, o + z * R, r: 0.0006, white: 0.25)
        k.text("0", o + z * (R + 0.05), size: R * 0.13)
        k.text("1", o - z * (R + 0.05), size: R * 0.13)
        if side {
            k.line(o - x * R, o + x * R, r: 0.0006, white: 0.25)
            k.text("+", o + x * (R + 0.05), size: 0.03, white: 0.8)
            k.text("-", o - x * (R + 0.05), size: 0.03, white: 0.8)
        }
    }

    private func blochLive(_ m: QuantumModel, _ k: Ink) {
        let v = m.bloch
        let x = bl(ex), y = bl(ey), z = bl(ez)
        let tip = bo + bl(v) * bR
        let ghost = m.lesson == .measure && m.collapsed != nil
        k.arrow(bo, tip, r: 0.004, white: ghost ? 0.35 : 1)
        k.sphere(tip, r: 0.011, white: ghost ? 0.35 : 1)

        switch m.lesson {
        case .phase:
            // The phase, drawn as a bold arc on the equator.
            k.circle(bo, bR * 0.45, x, y, r: 0.0022, white: 1, from: 0, to: m.phi / (2 * .pi))
            let axis = m.sideways ? x : z
            k.line(bo - axis * (bR * 1.14), bo + axis * (bR * 1.14), r: 0.0022, white: 0.9)
            let foot = bo + axis * ((m.sideways ? v.x : v.z) * bR)
            k.dash(tip, foot, white: 0.5)
            k.dot(foot, size: 0.008, white: 1)
            if m.sideways {
                bars(k, ("+", "-"), p: m.pPlus, counts: nil)
            } else {
                bars(k, ("0", "1"), p: m.p0, counts: nil)
            }
        case .gates:
            if m.gateTrail.count > 1 {
                k.tube(m.gateTrail.map { bo + bl($0) * bR }, r: 0.002, white: 0.7)
            }
            if let ax = m.gateAxis {
                let a = bl(ax)
                k.dash(bo - a * (bR * 1.3), bo + a * (bR * 1.3), r: 0.0014, white: 0.8)
                if let g = m.gateLog.last {
                    k.text(g.rawValue, bo + a * (bR * 1.3 + 0.045), size: 0.032)
                }
            }
            bars(k, ("0", "1"), p: (1 + v.z) / 2, counts: nil)
        default:
            // Height on the axis is what sets the odds.
            let foot = bo + z * (v.z * bR)
            k.dash(tip, foot, white: 0.5)
            k.dot(foot, size: 0.007, white: 0.9)
            if m.lesson == .measure, let c = m.collapsed {
                let pole = bo + z * (c == 0 ? bR : -bR)
                k.arrow(bo, pole, r: 0.005)
                k.sphere(pole, r: 0.017, pulse: true)
                k.text("MEASURED \(c)", pole + SIMD3(-0.19, 0, 0), size: 0.018)
            }
            bars(k, ("0", "1"), p: m.p0, counts: m.lesson == .measure ? m.shots : nil)
        }
    }

    /// Two probability bars. With `counts`, a tick marks the observed frequency.
    private func bars(_ k: Ink, _ names: (String, String), p: Float, counts: [Int]?) {
        let base: Float = -0.25, hmax: Float = 0.5, w: Float = 0.04
        let ps = [p, 1 - p], ns = [names.0, names.1]
        let total = counts.map { $0[0] + $0[1] } ?? 0
        for i in 0..<2 {
            let x: Float = 0.36 + Float(i) * 0.17
            k.frame(min: [x - w, base, -w], max: [x + w, base + hmax, w], white: 0.3)
            k.box(min: [x - w, base, -w], max: [x + w, base + max(0.002, ps[i] * hmax), w], white: 0.9)
            k.text(ns[i], [x, base - 0.045, 0], size: 0.032)
            k.text(percent(ps[i]), [x, base + hmax + 0.035, 0], size: 0.022, white: 0.85)
            if let c = counts, total > 0 {
                let yy = base + Float(c[i]) / Float(total) * hmax
                k.line([x - w - 0.02, yy, w + 0.003], [x + w + 0.02, yy, w + 0.003], r: 0.002)
                k.text("\(c[i])", [x, base - 0.095, 0], size: 0.02, white: 0.6)
            }
        }
        if total > 0 { k.text("TALLY", [0.445, base - 0.135, 0], size: 0.012, white: 0.45) }
    }

    // MARK: - 05 Interference (Mach–Zehnder)

    private struct MZ {
        static let yL: Float = -0.32, yU: Float = 0.04
        static let source = SIMD3<Float>(-0.62, yL, 0)
        static let split1 = SIMD3<Float>(-0.36, yL, 0)
        static let mirrorL = SIMD3<Float>(0.2, yL, 0)
        static let mirrorU = SIMD3<Float>(-0.36, yU, 0)
        static let split2 = SIMD3<Float>(0.2, yU, 0)
        static let detA = SIMD3<Float>(0.46, yU, 0)
        static let detB = SIMD3<Float>(0.2, 0.28, 0)
        static let plate = SIMD3<Float>(-0.08, yU, 0)
        static let block = SIMD3<Float>(-0.08, yL, 0)
    }

    private func mzStage(_ m: QuantumModel, _ k: Ink) {
        let d = SIMD3<Float>(0.045, 0.045, 0)
        k.line(MZ.source, MZ.split1, white: 0.35)
        k.tube([MZ.split1, MZ.mirrorU, MZ.split2], white: 0.35)
        if m.blocked {
            k.line(MZ.split1, MZ.block, white: 0.35)
            k.dash(MZ.block, MZ.mirrorL, white: 0.15)
            k.dash(MZ.mirrorL, MZ.split2, white: 0.15)
        } else {
            k.tube([MZ.split1, MZ.mirrorL, MZ.split2], white: 0.35)
        }
        for p in [MZ.split1, MZ.split2] {
            k.dash(p - d, p + d, r: 0.003, white: 1, pieces: 7)
        }
        for p in [MZ.mirrorL, MZ.mirrorU] {
            k.line(p - d, p + d, r: 0.004)
        }
        k.sphere(MZ.source, r: 0.018)
        k.text("SOURCE", MZ.source + SIMD3(0, -0.06, 0), size: 0.012, white: 0.55)
        k.text("SPLITTER", MZ.split1 + SIMD3(0, -0.08, 0), size: 0.012, white: 0.55)
        k.text("MIRROR", MZ.mirrorL + SIMD3(0.03, -0.08, 0), size: 0.012, white: 0.55)
        k.text("MIRROR", MZ.mirrorU + SIMD3(-0.03, 0.08, 0), size: 0.012, white: 0.55)
        k.text("SPLITTER", MZ.split2 + SIMD3(0.12, -0.07, 0), size: 0.012, white: 0.55)

        // One photon, drawn on both routes at once.
        let n = 80
        let upper = resample([MZ.source, MZ.split1, MZ.mirrorU, MZ.split2], n)
        k.traveler(upper, speed: 0.4)
        if m.blocked {
            let cut = Int(Float(n) * 0.54 / 1.18)
            let part = resample([MZ.source, MZ.split1, MZ.block], cut)
            k.traveler(part + Array(repeating: MZ.block, count: n - cut), speed: 0.4)
        } else {
            k.traveler(resample([MZ.source, MZ.split1, MZ.mirrorL, MZ.split2], n), speed: 0.4)
        }
    }

    private func mzLive(_ m: QuantumModel, _ k: Ink) {
        let pA = m.pA, pB = m.pB
        let phase = SIMD2<Float>(cos(m.mzPhase), sin(m.mzPhase))

        k.line(MZ.split2, MZ.detA, r: 0.0008 + 0.004 * pA.squareRoot(), white: CGFloat(0.2 + 0.8 * pA))
        k.line(MZ.split2, MZ.detB, r: 0.0008 + 0.004 * pB.squareRoot(), white: CGFloat(0.2 + 0.8 * pB))
        k.sphere(MZ.detA, r: 0.018 + 0.03 * pA, white: CGFloat(0.25 + 0.75 * pA))
        k.sphere(MZ.detB, r: 0.018 + 0.03 * pB, white: CGFloat(0.25 + 0.75 * pB))
        k.text("A  " + percent(pA), MZ.detA + SIMD3(0, -0.085, 0), size: 0.02)
        k.text("B  " + percent(pB), MZ.detB + SIMD3(-0.14, 0, 0), size: 0.02)

        // Phase plate on the upper route, with the arrow it turns.
        let pl = MZ.plate
        k.frame(min: pl + SIMD3(-0.012, -0.04, -0.012), max: pl + SIMD3(0.012, 0.04, 0.012), r: 0.001, white: 0.9)
        dial(k, at: pl + SIMD3(0, 0.1, 0), R: 0.038, parts: [phase], chain: false)
        k.text("PHASE", pl + SIMD3(0, 0.16, 0), size: 0.012, white: 0.55)

        if m.blocked {
            k.line(MZ.block + SIMD3(0, -0.05, 0), MZ.block + SIMD3(0, 0.05, 0), r: 0.007)
            k.text("BLOCKED", MZ.block + SIMD3(0, -0.085, 0), size: 0.014)
        } else {
            dial(k, at: MZ.block + SIMD3(0, -0.085, 0), R: 0.038, parts: [SIMD2(1, 0)], chain: false)
        }

        // Where the routes meet, the two arrows add tip to tail. A adds them, B subtracts.
        let lower: [SIMD2<Float>] = m.blocked ? [] : [SIMD2(0.5, 0)]
        dial(k, at: [0.68, MZ.yU, 0], R: 0.075, parts: lower + [phase * 0.5], chain: true)
        dial(k, at: [0.46, 0.31, 0], R: 0.075, parts: lower + [phase * -0.5], chain: true)
        k.text("ARROWS MEETING AT A", [0.68, MZ.yU - 0.105, 0], size: 0.011, white: 0.55)
        k.text("ARROWS MEETING AT B", [0.46, 0.415, 0], size: 0.011, white: 0.55)
    }

    /// A phasor clock in the xy plane. `chain` draws the parts tip to tail plus their sum.
    private func dial(_ k: Ink, at c: SIMD3<Float>, R: Float, parts: [SIMD2<Float>], chain: Bool) {
        k.circle(c, R, ex, ey, r: 0.0008, white: 0.4)
        var p = c
        for v in parts {
            let nxt = p + SIMD3(v.x, v.y, 0) * R
            k.arrow(p, nxt, r: chain ? 0.0014 : 0.0024, white: chain ? 0.55 : 1)
            p = nxt
        }
        guard chain else { return }
        if simd_distance(p, c) > 0.006 {
            k.arrow(c, p + SIMD3(0, 0, 0.003), r: 0.003)
        } else {
            k.sphere(c, r: 0.006)
        }
    }

    /// Re-spaces a polyline evenly so `TravelComponent` moves at constant speed.
    private func resample(_ pts: [SIMD3<Float>], _ n: Int) -> [SIMD3<Float>] {
        var cum: [Float] = [0]
        for i in 1..<pts.count { cum.append(cum[i - 1] + simd_distance(pts[i - 1], pts[i])) }
        let total = cum[cum.count - 1]
        return (0...n).map { i in
            let d = total * Float(i) / Float(max(1, n))
            var s = 1
            while s < pts.count - 1 && cum[s] < d { s += 1 }
            let seg = cum[s] - cum[s - 1]
            return simd_mix(pts[s - 1], pts[s], SIMD3(repeating: seg > 0 ? (d - cum[s - 1]) / seg : 0))
        }
    }

    // MARK: - 06 Entanglement

    private let pairCentres: [SIMD3<Float>] = [[-0.3, 0.14, 0], [0.3, 0.14, 0]]
    private let pairR: Float = 0.15
    private let pairBase: Float = -0.44
    private func pairX(_ i: Int) -> Float { -0.3 + 0.2 * Float(i) }

    private func pairStage(_ k: Ink) {
        for (i, o) in pairCentres.enumerated() {
            blochWire(k, at: o, R: pairR, side: false)
            k.text(i == 0 ? "QUBIT A" : "QUBIT B", o + SIMD3(0, 0.27, 0), size: 0.016, white: 0.6)
        }
        for i in 0..<4 {
            k.text(["00", "01", "10", "11"][i], [pairX(i), pairBase - 0.045, 0], size: 0.026)
        }
        k.line([-0.42, pairBase, 0], [0.42, pairBase, 0], r: 0.0008, white: 0.4)
    }

    private func pairLive(_ m: QuantumModel, _ k: Ink) {
        for (i, o) in pairCentres.enumerated() {
            let rv = m.reducedBloch(i)
            if simd_length(rv) > 0.05 {
                let tip = o + bl(rv) * pairR
                k.arrow(o, tip, r: 0.0035)
                k.sphere(tip, r: 0.008)
            } else {
                k.sphere(o, r: 0.012, pulse: true)
            }
        }

        // The link: brighter and thicker as the pair becomes more entangled.
        let c = m.concurrence
        if c > 0.02 {
            let x0 = pairCentres[0].x + pairR, x1 = pairCentres[1].x - pairR
            for j in -2...2 {
                let pts = (0...24).map { i -> SIMD3<Float> in
                    let t = Float(i) / 24
                    return [x0 + (x1 - x0) * t, 0.14 + Float(j) * 0.03 * sin(.pi * t), 0]
                }
                k.tube(pts, r: 0.0008 + 0.0014 * c, white: CGFloat(0.15 + 0.85 * c), sides: 4)
            }
            k.text("LINK " + percent(c), [0, 0.25, 0], size: 0.014, white: 0.7)
        }

        // Four amplitudes: height is size, the clock on top is phase.
        let total = m.pairTotal
        for i in 0..<4 {
            let a = m.amps[i], x = pairX(i), h = a.abs * 0.2
            k.box(min: [x - 0.035, pairBase, -0.035], max: [x + 0.035, pairBase + max(0.002, h), 0.035], white: 0.85)
            if a.abs > 0.03 {
                let u = a.abs > 0 ? SIMD2(a.re, a.im) / a.abs : SIMD2<Float>(1, 0)
                dial(k, at: [x, pairBase + h + 0.05, 0], R: 0.03, parts: [u], chain: false)
            }
            if total > 0 {
                k.text("\(m.pairShots[i])", [x, pairBase - 0.085, 0], size: 0.018, white: 0.6)
            }
        }
        if let last = m.pairLast {
            let x = pairX(last)
            k.frame(min: [x - 0.046, pairBase - 0.004, -0.046], max: [x + 0.046, pairBase + 0.21, 0.046], r: 0.0016, white: 1)
            k.text("MEASURED " + m.bits(last, width: 2), [0, -0.1, 0], size: 0.02)
        }
    }

    // MARK: - 07 Register

    private func registerLive(_ m: QuantumModel, _ k: Ink) {
        let n = m.nQubits, count = 1 << n
        let cols = 1 << ((n + 1) / 2), rows = 1 << (n / 2)
        let pitch = min(0.9 / Float(cols), 0.16), w = pitch * 0.36
        let base: Float = -0.3
        let h = max(0.003, 0.4 / Float(count).squareRoot())

        func cell(_ i: Int) -> (Float, Float) {
            ((Float(i % cols) - Float(cols - 1) / 2) * pitch, (Float(i / cols) - Float(rows - 1) / 2) * pitch)
        }
        let landed = Set(m.regLanded)
        for i in 0..<count {
            let (x, z) = cell(i)
            if let hit = m.regMeasured {
                let on = i == hit
                // Earlier misses stay as stubs, so the scatter builds up shot by shot.
                let top: Float = on ? 0.4 : landed.contains(i) ? 0.05 : 0.002
                k.box(min: [x - w, base, z - w], max: [x + w, base + top, z + w], white: on ? 1 : landed.contains(i) ? 0.5 : 0.22)
                if on { k.text(m.bits(i, width: n), [x, base + 0.44, z], size: 0.024) }
            } else {
                k.box(min: [x - w, base, z - w], max: [x + w, base + h, z + w], white: 0.8)
            }
        }

        // The answer you want: a ring on the floor and a marker above it.
        let (tx, tz) = cell(m.regTarget)
        let ring = max(w * 1.6, 0.012)
        k.circle([tx, base + 0.001, tz], ring, ex, ez, r: 0.0016, white: 1)
        k.line([tx, base, tz], [tx, base + 0.46, tz], r: 0.0006, white: 0.35)
        k.text("ANSWER", [tx, base - 0.035, tz + ring], size: 0.011, white: 0.7)
        if m.regMeasured != nil {
            k.text(m.regLastHit ? "HIT" : "MISS", [0, 0.2, 0], size: 0.03, white: m.regLastHit ? 1 : 0.6)
        }

        k.text("\(count.formatted()) AMPLITUDES", [0, 0.34, 0], size: 0.034)
        k.text((n == 1 ? "1 QUBIT" : "\(n) QUBITS") + " · 1 IN \(count.formatted()) PER SHOT", [0, 0.28, 0], size: 0.016, white: 0.6)
    }

    // MARK: - 08 Grover

    private func groverLive(_ m: QuantumModel, _ k: Ink) {
        let count = m.gAmps.count
        guard count > 0 else { return }
        let pitch = 1.0 / Float(count), w = pitch * 0.32
        let base: Float = -0.08, s: Float = 0.42
        k.line([-0.53, base, 0], [0.53, base, 0], r: 0.0008, white: 0.4)

        var xm: Float = 0, hm: Float = 0
        for i in 0..<count {
            let x = (Float(i) - Float(count - 1) / 2) * pitch
            let h = m.gAmps[i] * s
            let lo = min(0, h), hi = max(max(0, h), lo + 0.002)
            let marked = i == m.gMarked
            k.box(min: [x - w, base + lo, -w], max: [x + w, base + hi, w], white: marked ? 1 : 0.45)
            if marked { xm = x; hm = h }
        }
        let y = base + m.gMean * s
        k.dash([-0.53, y, w + 0.004], [0.53, y, w + 0.004], r: 0.001, white: 0.85)
        k.text("AVERAGE", [0.62, y, 0], size: 0.012, white: 0.7)
        k.text("MARKED", [xm, base + min(hm, 0) - 0.04, 0], size: 0.016)
        k.text(percent(m.gProb), [xm, base + max(hm, 0) + 0.04, 0], size: 0.022)
    }

    // MARK: - 09 Period finding

    private let ringR: Float = 0.3

    private func ringPoint(_ angle: Float, _ y: Float) -> SIMD3<Float> {
        tilt.act([ringR * sin(angle), y, ringR * cos(angle)])
    }

    private func periodStage(_ k: Ink) {
        let u = tilt.act(ex), w = tilt.act(ez)
        for y: Float in [-0.27, 0.27] {
            k.circle(tilt.act([0, y, 0]), ringR, u, w, r: 0.0007, white: 0.25)
        }
        k.line(tilt.act([0, -0.27, 0]), tilt.act([0, 0.27, 0]), r: 0.0005, white: 0.2)
    }

    private func periodLive(_ m: QuantumModel, _ k: Ink) {
        let seq = m.pSeq, found = m.periodFound
        let n = Float(m.period.n)
        let pts = seq.enumerated().map { x, f in
            ringPoint(2 * .pi * Float(x) / m.wrap, (Float(f) / n - 0.5) * 0.5)
        }
        k.tube(pts, r: 0.0007, white: found ? 0.5 : 0.28, sides: 3)
        for p in pts { k.dot(p, size: found ? 0.013 : 0.008) }
        k.text("START", pts[0] + SIMD3(0, -0.03, 0.01), size: 0.011, white: 0.6)

        if found {
            for c in 0..<m.period.r {
                let a = 2 * .pi * Float(c) / m.wrap
                k.line(ringPoint(a, -0.27), ringPoint(a, 0.27), r: 0.0008, white: 0.45)
            }
            k.text("PERIOD \(m.period.r)", [0, 0.44, 0], size: 0.032)
        } else {
            k.text(percent(m.alignment) + " ALIGNED", [0, 0.44, 0], size: 0.02, white: 0.7)
        }
    }

    // MARK: - 10–12 Lattices

    private func latticeStage(_ m: QuantumModel, _ k: Ink) {
        let reach: Float = 0.5
        for i in -4...4 { for j in -4...4 { for l in -4...4 {
            let p = m.combine(m.good, [i, j, l])
            let d = simd_length(p)
            guard d < reach else { continue }
            k.dot(p, size: 0.0045 + 0.003 * (1 - d / reach), white: 0.5)
        }}}
        k.sphere(.zero, r: 0.008)
        k.text("0", [0, -0.03, 0], size: 0.016, white: 0.6)
    }

    private func walkLive(_ m: QuantumModel, _ k: Ink) {
        let g = m.good
        for (i, v) in g.enumerated() {
            k.arrow(.zero, v, r: 0.002, white: 0.55)
            k.text("b\(i + 1)", v + simd_normalize(v) * 0.03, size: 0.016, white: 0.7)
        }
        var p = SIMD3<Float>.zero
        for i in 0..<3 where m.coefs[i] != 0 {
            let nxt = p + g[i] * Float(m.coefs[i])
            k.arrow(p, nxt, r: 0.0035)
            p = nxt
        }
        k.sphere(p, r: 0.013)

        let t = m.combine(g, m.targetCoefs)
        let reached = m.coefs == m.targetCoefs
        k.circle(t, 0.032, ex, ey, r: 0.0012, white: 1)
        k.circle(t, 0.032, ex, ez, r: 0.0012, white: 0.7)
        k.circle(t, 0.032, ey, ez, r: 0.0012, white: 0.7)
        if !reached { k.sphere(t, r: 0.006, white: 0.8, pulse: true) }
        k.text(reached ? "REACHED" : "TARGET", t + SIMD3(0, 0.055, 0), size: 0.015)
    }

    /// Basis arrows plus the cell they span (a neat box, or a long sliver).
    private func basisLive(_ b: [SIMD3<Float>], _ k: Ink) {
        for (i, v) in b.enumerated() {
            k.arrow(.zero, v, r: 0.003)
            k.text("b\(i + 1)", v + simd_normalize(v) * 0.035, size: 0.018)
        }
        let c: [SIMD3<Float>] = [.zero, b[0], b[1], b[2], b[0] + b[1], b[0] + b[2], b[1] + b[2], b[0] + b[1] + b[2]]
        for (i, j) in [(1, 4), (1, 5), (2, 4), (2, 6), (3, 5), (3, 6), (4, 7), (5, 7), (6, 7)] {
            k.dash(c[i], c[j], r: 0.001, white: 0.65)
        }
    }

    private func reduceLive(_ m: QuantumModel, _ k: Ink) {
        basisLive(m.work, k)
        let r = m.lambda1
        k.circle(.zero, r, ex, ey, r: 0.0008, white: 0.4)
        k.circle(.zero, r, ex, ez, r: 0.0008, white: 0.3)
        k.circle(.zero, r, ey, ez, r: 0.0008, white: 0.3)
        if m.reduced { k.text("REDUCED", [0, 0.5, 0], size: 0.028) }
    }

    // MARK: - 13 Learning With Errors (a winding on a torus)

    private let torusTilt = simd_quatf(angle: -0.5, axis: [1, 0, 0])
    private let tR: Float = 0.3, tr: Float = 0.1

    /// Position around the ring for clock value `a` (0 at the top, clockwise).
    private func torusU(_ a: Float) -> Float { .pi / 2 - 2 * .pi * a / Float(QuantumModel.q) }

    private func torus(_ u: Float, _ v: Float, _ rr: Float) -> SIMD3<Float> {
        let d = tR + rr * cos(v)
        return torusTilt.act([d * cos(u), d * sin(u), rr * sin(v)])
    }

    private func torusStage(_ k: Ink) {
        let z = torusTilt.act(ez)
        for a in 0..<QuantumModel.q {
            let u = torusU(Float(a))
            let radial = torusTilt.act([cos(u), sin(u), 0])
            k.circle(radial * tR, tr, radial, z, r: 0.0005, white: 0.22)
        }
        for i in 0..<4 {
            let v = Float(i) * .pi / 2
            k.circle(z * (tr * sin(v)), tR + tr * cos(v), torusTilt.act(ex), torusTilt.act(ey), r: 0.0005, white: 0.22)
        }
    }

    private func torusLive(_ m: QuantumModel, _ k: Ink) {
        let q = Float(QuantumModel.q)
        let g = Float(m.guess), solved = m.guess == m.secret
        let n = 160 + 36 * m.guess
        let pts = (0...n).map { i -> SIMD3<Float> in
            let t = Float(i) / Float(n)
            return torus(.pi / 2 - 2 * .pi * t, 2 * .pi * g * t, tr)
        }
        k.tube(pts, r: solved ? 0.0026 : 0.0015, white: solved ? 1 : 0.8, sides: 4)

        for i in m.lweA.indices {
            let p = torus(torusU(Float(m.lweA[i])), 2 * .pi * Float(m.lweB(i)) / q, tr + 0.008)
            let hit = m.lweHit(i)
            k.dot(p, size: hit ? 0.012 : 0.007, white: hit ? 1 : 0.4)
        }
        k.text("\(m.lweHits) OF \(m.lweA.count) DOTS ON YOUR WINDING", [0, -0.48, 0], size: 0.016, white: 0.8)
        if solved { k.text("SECRET = \(m.secret)", [0, 0.48, 0], size: 0.03) }
    }

    // MARK: - 14 Encrypt one bit (the clock)

    private let clockR: Float = 0.3

    private func clockPoint(_ value: Float, _ radius: Float) -> SIMD3<Float> {
        let a = 2 * .pi * value / Float(QuantumModel.q)
        return [radius * sin(a), radius * cos(a), 0]
    }

    private func clockStage(_ k: Ink) {
        k.circle(.zero, clockR, ey, ex, r: 0.0012, white: 0.55)
        for i in 0..<QuantumModel.q {
            k.line(clockPoint(Float(i), clockR - 0.012), clockPoint(Float(i), clockR + 0.012), r: 0.0008, white: 0.4)
        }
        k.dash([-0.42, 0, 0], [0.42, 0, 0], white: 0.45)
        k.text("0", [0, clockR + 0.085, 0], size: 0.04)
        k.text("1", [0, -clockR - 0.085, 0], size: 0.04)
        k.text("READS AS 0", [0.57, 0.035, 0], size: 0.013, white: 0.6)
        k.text("READS AS 1", [0.57, -0.035, 0], size: 0.013, white: 0.6)
    }

    private func clockLive(_ m: QuantumModel, _ k: Ink) {
        let q = Float(QuantumModel.q)
        func lane(_ i: Int) -> Float {
            clockR - 0.035 - 0.07 * (Float(i) * 0.618).truncatingRemainder(dividingBy: 1)
        }

        if m.eaves {
            for (i, d) in m.sentDots.enumerated() { k.dot(clockPoint(d.mask, lane(i)), size: 0.008, white: 0.7) }
            k.text("NO SECRET", [0, 0.03, 0], size: 0.03)
            k.text("EVERY VALUE LOOKS RANDOM", [0, -0.025, 0], size: 0.012, white: 0.6)
            return
        }

        // Where the message should land, and how far noise can push it.
        let centre = Float(m.bit) * 0.5
        let spread = min(0.5, 2 * m.encNoise / q)
        k.circle(.zero, clockR + 0.03, ey, ex, r: 0.003, white: 0.85, from: centre - spread, to: centre + spread)
        k.sphere(clockPoint(Float(m.bit) * q / 2, clockR), r: 0.015)

        for (i, d) in m.sentDots.enumerated() {
            let p = clockPoint(d.value, lane(i))
            if d.ok {
                k.dot(p, size: 0.008, white: 0.8)
            } else {
                k.line(p + SIMD3(-0.012, -0.012, 0), p + SIMD3(0.012, 0.012, 0), r: 0.002)
                k.line(p + SIMD3(-0.012, 0.012, 0), p + SIMD3(0.012, -0.012, 0), r: 0.002)
            }
        }
        if let read = m.lastRead, let ok = m.sentDots.last?.ok {
            k.text("READ \(read)", [0, 0.03, 0], size: 0.045)
            k.text(ok ? "CORRECT" : "WRONG", [0, -0.035, 0], size: 0.014, white: ok ? 0.6 : 1)
        }
    }

    // MARK: - 15 What survives

    private let towerBase: Float = -0.38

    private func towersLive(_ m: QuantumModel, _ k: Ink) {
        let w: Float = 0.07, scale: Float = 0.7 / 256
        for (i, l) in QuantumModel.locks.enumerated() {
            let x = (Float(i) - 2) * 0.27
            let bits = m.lockBits(l)
            let h = max(0.004, bits * scale)
            k.frame(min: [x - w, towerBase, -w], max: [x + w, towerBase + l.classical * scale, w], white: 0.22)
            k.box(min: [x - w, towerBase, -w], max: [x + w, towerBase + h, w], white: l.rests == "LATTICE" ? 1 : 0.5)
            k.text(l.name, [x, towerBase - 0.04, 0], size: 0.017)
            k.text(l.rests, [x, towerBase - 0.07, 0], size: 0.011, white: 0.5)
            k.text(bits < 1 ? "BROKEN" : "\(Int(bits.rounded())) BITS", [x, towerBase + h + 0.035, 0], size: 0.018)
        }
        k.text(m.quantumAttacker ? "ATTACKER: QUANTUM COMPUTER" : "ATTACKER: CLASSICAL SUPERCOMPUTER",
               [0, 0.46, 0], size: 0.02, white: 0.7)
    }
}
