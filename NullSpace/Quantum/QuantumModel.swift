import Foundation
import Observation
import simd

/// A complex amplitude: the "little arrow" every lesson talks about.
struct Cx: Equatable {
    var re: Float = 0
    var im: Float = 0

    static let zero = Cx()
    static let one = Cx(re: 1)

    static func + (a: Cx, b: Cx) -> Cx { Cx(re: a.re + b.re, im: a.im + b.im) }
    static func - (a: Cx, b: Cx) -> Cx { Cx(re: a.re - b.re, im: a.im - b.im) }
    static func * (a: Cx, b: Cx) -> Cx { Cx(re: a.re * b.re - a.im * b.im, im: a.re * b.im + a.im * b.re) }
    static func * (k: Float, a: Cx) -> Cx { Cx(re: k * a.re, im: k * a.im) }

    var conj: Cx { Cx(re: re, im: -im) }
    var norm2: Float { re * re + im * im }
    var abs: Float { norm2.squareRoot() }
    var arg: Float { atan2(im, re) }

    static func mix(_ a: Cx, _ b: Cx, _ t: Float) -> Cx { (1 - t) * a + t * b }
}

/// State and simulation for every lesson in the Quantum Lab.
///
/// Everything here is exact for the small systems shown: real state vectors, real Grover
/// iterations, real modular arithmetic, real lattice reduction. Only the scale is a toy.
@Observable
@MainActor
final class QuantumModel {
    private(set) var revision = 0
    private(set) var completed: Set<Int> = []
    private(set) var busy = false

    var step = 0 {
        didSet { if step != oldValue { enter() } }
    }

    var lesson: Lesson { Lesson(rawValue: step) ?? .qubit }
    var isDone: Bool { completed.contains(step) }
    var isLast: Bool { step == Lesson.allCases.count - 1 }

    /// Static scenery is rebuilt only when this changes.
    var stageKey: String { "\(step)" + (lesson == .interference && blocked ? "-blocked" : "") }

    @ObservationIgnored private var anim: Task<Void, Never>?
    @ObservationIgnored private var entering = false

    init() {
        let s: Float = 0.15
        // Turned to a three-quarter view so no basis vector points straight at the viewer.
        let view = simd_quatf(angle: 0.4, axis: [1, 0, 0]) * simd_quatf(angle: -0.6, axis: [0, 1, 0])
        let g: [SIMD3<Float>] = [SIMD3(1.0, 0.08, -0.05), SIMD3(0.06, 1.0, 0.1), SIMD3(-0.04, 0.07, 1.0)].map { view.act($0 * s) }
        var shortest = Float.infinity
        for i in -2...2 { for j in -2...2 { for k in -2...2 where (i, j, k) != (0, 0, 0) {
            let v = g[0] * Float(i) + g[1] * Float(j) + g[2] * Float(k)
            shortest = min(shortest, simd_length(v))
        }}}
        good = g
        work = g
        lambda1 = shortest
        enter()
    }

    func next() { step = isLast ? 0 : step + 1 }
    func back() { step = max(0, step - 1) }

    // MARK: - 01–03 One qubit

    /// Angle down from the north pole (0 = definitely 0, π = definitely 1).
    var theta: Float = 0.5 {
        didSet {
            collapsed = nil
            // A tally only means something for one tilt: start over when the arrow moves.
            if lesson == .measure, theta != oldValue { shots = [0, 0] }
            touch()
        }
    }
    /// Angle around the equator: the phase.
    var phi: Float = 0 { didSet { touch() } }
    /// Measure along the horizontal axis instead of the vertical one.
    var sideways = false { didSet { touch() } }
    private(set) var shots = [0, 0]
    private(set) var collapsed: Int?

    var p0: Float { let c = cos(theta / 2); return c * c }
    var pPlus: Float { (1 + sin(theta) * cos(phi)) / 2 }

    /// Bloch vector in physics axes (z up = 0).
    var bloch: SIMD3<Float> {
        lesson == .gates ? gateVec : SIMD3(sin(theta) * cos(phi), sin(theta) * sin(phi), cos(theta))
    }

    func measure(_ n: Int) {
        var last = 0
        for _ in 0..<n {
            last = Float.random(in: 0..<1) < p0 ? 0 : 1
            shots[last] += 1
        }
        collapsed = last
        touch()
    }

    /// Lessons where the Bloch arrow can be grabbed and dragged by hand.
    var arrowGrabbable: Bool { lesson == .qubit || lesson == .measure || lesson == .phase }

    /// Point the arrow along `v` (physics axes, any length) from a hand drag.
    /// In THE HIDDEN DIAL the arrow stays on the equator, so only the phase moves.
    func grabArrow(_ v: SIMD3<Float>) {
        guard arrowGrabbable, simd_length(v) > 1e-3 else { return }
        let u = simd_normalize(v)
        var t = acos(max(-1, min(1, u.z)))
        var f = atan2(u.y, u.x)
        if f < 0 { f += 2 * .pi }
        // Hands shake: settle onto the poles and the equator when close.
        for snap: Float in [0, .pi / 2, .pi] where abs(t - snap) < 0.05 { t = snap }
        if lesson == .phase {
            for snap: Float in [0, .pi, 2 * .pi] where abs(f - snap) < 0.05 { f = snap.truncatingRemainder(dividingBy: 2 * .pi) }
            phi = f
            return
        }
        // Near a pole the phase is meaningless and jumps around; keep the last one.
        if sin(t) > 0.05 { phi = f }
        theta = t
    }

    func clearShots() {
        shots = [0, 0]
        collapsed = nil
        touch()
    }

    // MARK: - 04 Gates

    enum Gate: String, CaseIterable {
        case h = "H", x = "X", z = "Z", s = "S"
    }

    private(set) var gateVec = SIMD3<Float>(0, 0, 1)
    private(set) var gateLog: [Gate] = []
    private(set) var gateAxis: SIMD3<Float>?
    private(set) var gateTrail: [SIMD3<Float>] = []

    func apply(_ g: Gate) {
        guard !busy else { return }
        var axis = SIMD3<Float>(0, 0, 1)
        var angle = Float.pi
        switch g {
        case .x: axis = [1, 0, 0]
        case .z: break
        case .s: angle = .pi / 2
        case .h: axis = simd_normalize(SIMD3<Float>(1, 0, 1))
        }
        let from = gateVec
        gateAxis = axis
        gateTrail = [from]
        gateLog.append(g)
        tween(0.7) { t in
            self.gateVec = simd_quatf(angle: angle * t, axis: axis).act(from)
            self.gateTrail.append(self.gateVec)
        } done: {
            self.gateVec = simd_normalize(simd_quatf(angle: angle, axis: axis).act(from))
        }
    }

    func resetGates() {
        stopAnim()
        gateVec = [0, 0, 1]
        gateLog = []
        gateAxis = nil
        gateTrail = []
        touch()
    }

    // MARK: - 05 Interference

    var mzPhase: Float = 2.2 { didSet { touch() } }
    var blocked = false { didSet { touch() } }

    var pA: Float { let c = cos(mzPhase / 2); return blocked ? 0.25 : c * c }
    var pB: Float { let s = sin(mzPhase / 2); return blocked ? 0.25 : s * s }

    // MARK: - 06 Entanglement

    enum PairGate { case hA, cnot, xB, zA }

    /// Amplitudes of 00, 01, 10, 11 (A is the left bit).
    private(set) var amps: [Cx] = [.one, .zero, .zero, .zero]
    private(set) var pairShots = [0, 0, 0, 0]
    private(set) var pairLast: Int?
    private(set) var pairLog: [String] = []

    func pair(_ g: PairGate) {
        guard !busy else { return }
        let a = amps
        var n = a
        let k = Float(0.5).squareRoot()
        switch g {
        case .hA:
            n[0] = k * (a[0] + a[2]); n[2] = k * (a[0] - a[2])
            n[1] = k * (a[1] + a[3]); n[3] = k * (a[1] - a[3])
            pairLog.append("H")
        case .cnot:
            n[2] = a[3]; n[3] = a[2]
            pairLog.append("CNOT")
        case .xB:
            n[0] = a[1]; n[1] = a[0]; n[2] = a[3]; n[3] = a[2]
            pairLog.append("X")
        case .zA:
            n[2] = -1 * a[2]; n[3] = -1 * a[3]
            pairLog.append("Z")
        }
        pairShots = [0, 0, 0, 0]
        pairLast = nil
        tween(0.45) { t in
            self.amps = (0..<4).map { Cx.mix(a[$0], n[$0], t) }
        } done: {
            self.amps = n
        }
    }

    func measurePair(_ n: Int) {
        guard !busy else { return }
        let probs = amps.map(\.norm2)
        for _ in 0..<n {
            var r = Float.random(in: 0..<1)
            var pick = 3
            for i in 0..<4 {
                if r < probs[i] { pick = i; break }
                r -= probs[i]
            }
            pairShots[pick] += 1
            pairLast = pick
        }
        touch()
    }

    func resetPair() {
        stopAnim()
        amps = [.one, .zero, .zero, .zero]
        pairShots = [0, 0, 0, 0]
        pairLast = nil
        pairLog = []
        touch()
    }

    /// What one qubit looks like on its own (its reduced state). Shrinks to zero when entangled.
    func reducedBloch(_ which: Int) -> SIMD3<Float> {
        let a = amps
        if which == 0 {
            let c = a[0].conj * a[2] + a[1].conj * a[3]
            return SIMD3(2 * c.re, 2 * c.im, a[0].norm2 + a[1].norm2 - a[2].norm2 - a[3].norm2)
        }
        let c = a[0].conj * a[1] + a[2].conj * a[3]
        return SIMD3(2 * c.re, 2 * c.im, a[0].norm2 + a[2].norm2 - a[1].norm2 - a[3].norm2)
    }

    /// 0 = independent qubits, 1 = maximally entangled.
    var concurrence: Float { 2 * (amps[0] * amps[3] - amps[1] * amps[2]).abs }
    var pairTotal: Int { pairShots.reduce(0, +) }
    var pairAgree: Int { pairShots[0] + pairShots[3] }

    // MARK: - 07 Register

    /// Shots allowed once the register is big, to show how hopeless guessing is.
    static let bigShots = 10

    var nQubits = 1 {
        didSet { if nQubits != oldValue { newRegisterTarget(); touch() } }
    }
    private(set) var regMeasured: Int?
    /// The one row you are hoping to land on.
    private(set) var regTarget = 0
    /// Rows already landed on at this size, oldest first.
    private(set) var regLanded: [Int] = []
    private(set) var regHits = 0
    private(set) var regShots = 0
    /// Landed on the answer with a small register (up to 3 qubits).
    private(set) var regSmallHit = false
    /// Shots fired with all 10 qubits.
    private(set) var regBigShots = 0

    var regCount: Int { 1 << nQubits }
    var regLastHit: Bool { regMeasured != nil && regMeasured == regTarget }

    func measureRegister() {
        let r = Int.random(in: 0..<regCount)
        regMeasured = r
        regShots += 1
        regLanded.append(r)
        if regLanded.count > 40 { regLanded.removeFirst() }
        if r == regTarget {
            regHits += 1
            if nQubits <= 3 { regSmallHit = true }
        }
        if nQubits == 10 { regBigShots += 1 }
        touch()
    }

    private func newRegisterTarget() {
        regTarget = Int.random(in: 0..<regCount)
        regMeasured = nil
        regLanded = []
        regHits = 0
        regShots = 0
    }

    func bits(_ value: Int, width: Int) -> String {
        let s = String(value, radix: 2)
        return String(repeating: "0", count: max(0, width - s.count)) + s
    }

    // MARK: - 08 Grover

    var gQubits = 4 {
        didSet { if gQubits != oldValue { resetGrover() } }
    }
    private(set) var gAmps: [Float] = []
    private(set) var gMarked = 0
    private(set) var gRounds = 0
    private(set) var gFlipped = false

    var gCount: Int { 1 << gQubits }
    var gProb: Float { gAmps.indices.contains(gMarked) ? gAmps[gMarked] * gAmps[gMarked] : 0 }
    var gMean: Float { gAmps.isEmpty ? 0 : gAmps.reduce(0, +) / Float(gAmps.count) }
    var gOptimal: Int { Int(Float.pi / 4 * Float(gCount).squareRoot()) }

    func resetGrover() {
        stopAnim()
        let n = gCount
        gAmps = Array(repeating: 1 / Float(n).squareRoot(), count: n)
        gMarked = Int.random(in: 1..<(n - 1))
        gRounds = 0
        gFlipped = false
        touch()
    }

    /// The oracle: flip the sign of the marked amplitude.
    func groverMark() {
        guard !busy else { return }
        let a = gAmps
        var n = a
        n[gMarked] = -a[gMarked]
        gFlipped.toggle()
        tweenAmps(a, n)
    }

    /// The diffuser: reflect every amplitude about the mean.
    func groverAmplify() {
        guard !busy else { return }
        let a = gAmps
        let mean = gMean
        let n = a.map { 2 * mean - $0 }
        if gFlipped { gRounds += 1 }
        gFlipped = false
        tweenAmps(a, n)
    }

    private func tweenAmps(_ a: [Float], _ n: [Float]) {
        tween(0.5) { t in
            self.gAmps = zip(a, n).map { $0 + ($1 - $0) * t }
        } done: {
            self.gAmps = n
        }
    }

    // MARK: - 09 Period finding

    struct PeriodCase {
        let n: Int, a: Int, r: Int
    }

    static let periodCases = [PeriodCase(n: 15, a: 7, r: 4), PeriodCase(n: 21, a: 2, r: 6), PeriodCase(n: 35, a: 2, r: 12)]
    static let periodSamples = 48

    var pCase = 0 {
        didSet { if pCase != oldValue { wrap = 5; touch() } }
    }
    var wrap: Float = 5 { didSet { touch() } }

    var period: PeriodCase { Self.periodCases[pCase] }

    /// a^x mod N for x = 0, 1, 2…
    var pSeq: [Int] {
        var v = 1
        return (0..<Self.periodSamples).map { _ in
            defer { v = v * period.a % period.n }
            return v
        }
    }

    /// How well the dots stack at this wrap: 1 when every repeat lands on the same spot.
    var alignment: Float {
        let r = period.r
        var total: Float = 0
        for c in 0..<r {
            var sum = Cx.zero
            var count: Float = 0
            var x = c
            while x < Self.periodSamples {
                let ang = 2 * Float.pi * Float(x) / wrap
                sum = sum + Cx(re: cos(ang), im: sin(ang))
                count += 1
                x += r
            }
            total += sum.abs / count
        }
        return total / Float(r)
    }

    var periodFound: Bool { abs(wrap - Float(period.r)) < 0.01 }

    /// The two factors that fall out of the period.
    var factors: (half: Int, p: Int, q: Int) {
        let c = period
        var h = 1
        for _ in 0..<(c.r / 2) { h = h * c.a % c.n }
        return (h, Self.gcd(h - 1, c.n), Self.gcd(h + 1, c.n))
    }

    static func gcd(_ a: Int, _ b: Int) -> Int { b == 0 ? abs(a) : gcd(b, a % b) }

    // MARK: - 10–12 Lattices

    /// A short, nearly square basis.
    let good: [SIMD3<Float>]
    /// Length of the shortest non-zero lattice vector.
    let lambda1: Float

    private(set) var coefs = [0, 0, 0]
    private(set) var targetCoefs = [1, -1, 1]

    func bump(_ i: Int, _ d: Int) {
        coefs[i] = max(-2, min(2, coefs[i] + d))
        touch()
    }

    func newTarget() {
        var t = targetCoefs
        repeat {
            t = (0..<3).map { _ in Int.random(in: -2...2) }
        } while t.filter({ $0 != 0 }).count < 2 || simd_length(combine(good, t)) > 0.42 || t == targetCoefs
        targetCoefs = t
        coefs = [0, 0, 0]
        touch()
    }

    func combine(_ b: [SIMD3<Float>], _ c: [Int]) -> SIMD3<Float> {
        b[0] * Float(c[0]) + b[1] * Float(c[1]) + b[2] * Float(c[2])
    }

    /// Each step adds one basis vector to another: the lattice is untouched, the basis gets worse.
    static let scrambleOps = [(0, 1), (1, 2), (2, 0), (0, 2), (1, 0)]
    static let scrambleMax = 4

    var scramble = 0 {
        didSet { if scramble != oldValue { touch() } }
    }

    func scrambled(_ level: Int) -> [SIMD3<Float>] {
        var b = good
        for (i, j) in Self.scrambleOps.prefix(level) { b[i] += b[j] }
        return b
    }

    func lengths(_ b: [SIMD3<Float>]) -> [Float] { b.map { simd_length($0) } }
    func volume(_ b: [SIMD3<Float>]) -> Float { abs(simd_dot(b[0], simd_cross(b[1], b[2]))) }
    /// 1 for a perfect box, larger as the arrows lean into each other.
    func skew(_ b: [SIMD3<Float>]) -> Float { lengths(b).reduce(1, *) / volume(b) }

    private(set) var work: [SIMD3<Float>]
    private(set) var reduceSteps = 0
    private(set) var reduced = false
    private(set) var lastReduce: String?

    func rescramble() {
        stopAnim()
        work = scrambled(Self.scrambleOps.count)
        reduceSteps = 0
        reduced = false
        lastReduce = nil
        touch()
    }

    private func bestReduction() -> (i: Int, v: SIMD3<Float>, text: String)? {
        var best: (i: Int, v: SIMD3<Float>, text: String)?
        var bestGain: Float = 1e-4
        for i in 0..<3 { for j in 0..<3 where i != j {
            let m = (simd_dot(work[i], work[j]) / simd_length_squared(work[j])).rounded()
            guard m != 0 else { continue }
            let v = work[i] - m * work[j]
            let gain = simd_length(work[i]) - simd_length(v)
            if gain > bestGain {
                bestGain = gain
                let k = abs(Int(m))
                best = (i, v, "b\(i + 1) \(m > 0 ? "−" : "+") \(k == 1 ? "" : "\(k)·")b\(j + 1)")
            }
        }}
        return best
    }

    /// One greedy size-reduction step, the move LLL is built from.
    func reduceStep() {
        guard !busy, !reduced else { return }
        guard let b = bestReduction() else {
            reduced = true
            touch()
            return
        }
        let from = work[b.i]
        reduceSteps += 1
        lastReduce = b.text
        tween(0.6) { t in
            self.work[b.i] = simd_mix(from, b.v, SIMD3(repeating: t))
        } done: {
            self.work[b.i] = b.v
            if self.bestReduction() == nil { self.reduced = true }
        }
    }

    // MARK: - 13 Learning With Errors

    static let q = 23
    static let lweSamples = 36

    private(set) var secret = 5
    var guess = 1 {
        didSet { if guess != oldValue { touch() } }
    }
    var lweNoise: Float = 1 { didSet { touch() } }
    private(set) var lweA: [Int] = []
    private(set) var lweZ: [Float] = []

    func newSecret() {
        secret = Int.random(in: 3...21)
        lweA = (0..<Self.lweSamples).map { _ in Int.random(in: 1..<Self.q) }
        lweZ = (0..<Self.lweSamples).map { _ in Self.gauss() }
        guess = 1
        touch()
    }

    /// Public sample: b = a·s + e (mod q).
    func lweB(_ i: Int) -> Int {
        Self.mod(lweA[i] * secret + Int((lweNoise * lweZ[i]).rounded()), Self.q)
    }

    /// How far sample i sits from the guessed winding.
    func lweResidual(_ i: Int) -> Int {
        let r = Self.mod(lweB(i) - lweA[i] * guess, Self.q)
        return r > Self.q / 2 ? r - Self.q : r
    }

    var lweBand: Int { Int((2 * lweNoise).rounded(.up)) }
    func lweHit(_ i: Int) -> Bool { abs(lweResidual(i)) <= lweBand }
    var lweHits: Int { lweA.indices.filter { lweHit($0) }.count }

    static func mod(_ a: Int, _ n: Int) -> Int { ((a % n) + n) % n }

    static func gauss() -> Float {
        let u = Float.random(in: 1e-6..<1), v = Float.random(in: 0..<1)
        return (-2 * log(u)).squareRoot() * cos(2 * .pi * v)
    }

    // MARK: - 14 Encrypt one bit

    struct Sent {
        let value: Float    // what the receiver sees after subtracting the secret
        let mask: Float     // what an eavesdropper sees: uniform on the clock
        let ok: Bool
    }

    var bit = 0 { didSet { touch() } }
    var encNoise: Float = 1.2 {
        didSet { if encNoise != oldValue { clearSent() } }
    }
    var eaves = false { didSet { touch() } }
    private(set) var sentDots: [Sent] = []
    private(set) var sentCount = 0
    private(set) var sentErrors = 0
    private(set) var lastRead: Int?
    @ObservationIgnored private var sawOK = false
    @ObservationIgnored private var sawError = false

    func send(_ n: Int) {
        let q = Float(Self.q)
        for _ in 0..<n {
            var v = Float(bit) * q / 2 + encNoise * Self.gauss()
            v -= q * (v / q).rounded()                    // centre on (−q/2, q/2]
            let read = abs(v) < q / 4 ? 0 : 1
            let ok = read == bit
            sentCount += 1
            if ok { sawOK = true } else { sentErrors += 1; sawError = true }
            lastRead = read
            sentDots.append(Sent(value: v, mask: Float.random(in: 0..<q), ok: ok))
        }
        if sentDots.count > 90 { sentDots.removeFirst(sentDots.count - 90) }
        touch()
    }

    func clearSent() {
        sentDots = []
        sentCount = 0
        sentErrors = 0
        lastRead = nil
        touch()
    }

    // MARK: - 15 What survives

    struct Lock {
        let name: String, rests: String
        let classical: Float, quantum: Float
    }

    /// Bits of work for the best known attack. ML-KEM figures are the Kyber core-SVP estimates.
    static let locks = [
        Lock(name: "RSA-2048", rests: "FACTORING", classical: 112, quantum: 0),
        Lock(name: "ECC P-256", rests: "CURVES", classical: 128, quantum: 0),
        Lock(name: "AES-128", rests: "SEARCH", classical: 128, quantum: 64),
        Lock(name: "AES-256", rests: "SEARCH", classical: 256, quantum: 128),
        Lock(name: "ML-KEM-768", rests: "LATTICE", classical: 182, quantum: 165),
    ]

    var quantumAttacker = false {
        didSet {
            guard quantumAttacker != oldValue, !entering else { return }
            let from = towerT, to: Float = quantumAttacker ? 1 : 0
            tween(0.9) { t in self.towerT = from + (to - from) * t }
        }
    }
    private(set) var towerT: Float = 0

    func lockBits(_ l: Lock) -> Float { l.classical + (l.quantum - l.classical) * towerT }

    // MARK: - Progress

    private func goalReached() -> Bool {
        switch lesson {
        case .qubit: abs(p0 - 0.5) < 0.02
        case .measure: shots[0] + shots[1] >= 100
        case .phase: sideways && abs(pPlus - 0.5) > 0.48
        case .gates: !busy && gateVec.z < -0.98 && !gateLog.contains(.x)
        case .interference: !blocked && pB < 0.01
        case .entangle: !busy && concurrence > 0.99 && pairTotal >= 20
        case .register: regSmallHit && regBigShots >= Self.bigShots
        case .grover: !busy && gProb > 0.9
        case .period: periodFound
        case .lattice: coefs == targetCoefs
        case .bases: scramble == Self.scrambleMax
        case .reduce: reduced
        case .lwe: guess == secret
        case .encrypt: sawOK && sawError
        case .survive: quantumAttacker
        }
    }

    private func touch() {
        guard !entering else { return }
        revision += 1
        if !completed.contains(step), goalReached() { completed.insert(step) }
    }

    /// Reset the lesson being entered to its opening position.
    private func enter() {
        stopAnim()
        entering = true
        switch lesson {
        case .qubit:
            theta = 0.5; phi = 0
        case .measure:
            theta = 1.2; phi = 0; shots = [0, 0]; collapsed = nil
        case .phase:
            theta = .pi / 2; phi = 1.1; sideways = false
        case .gates:
            resetGates()
        case .interference:
            mzPhase = 2.2; blocked = false
        case .entangle:
            resetPair()
        case .register:
            nQubits = 1; newRegisterTarget(); regSmallHit = false; regBigShots = 0
        case .grover:
            gQubits = 4; resetGrover()
        case .period:
            pCase = 0; wrap = 5
        case .lattice:
            newTarget()
        case .bases:
            scramble = 0
        case .reduce:
            rescramble()
        case .lwe:
            lweNoise = 1; newSecret()
        case .encrypt:
            bit = 0; encNoise = 1.2; eaves = false; clearSent(); sawOK = false; sawError = false
        case .survive:
            quantumAttacker = false; towerT = 0
        }
        entering = false
        touch()
    }

    #if DEBUG
    /// `-play` launch flag: perform each lesson's task so screenshots show the solved state.
    func debugPlay() {
        Task {
            func wait() async { try? await Task.sleep(for: .milliseconds(900)) }
            switch lesson {
            case .qubit: theta = .pi / 2
            case .measure: measure(100)
            case .phase: sideways = true; phi = 0
            case .gates: for g in [Gate.h, .z, .h] { apply(g); await wait() }
            case .interference: mzPhase = 0
            case .entangle: pair(.hA); await wait(); pair(.cnot); await wait(); measurePair(20)
            case .register:
                while !regSmallHit { measureRegister(); await wait() }
                nQubits = 10
                for _ in 0..<Self.bigShots { measureRegister(); await wait() }
            case .grover: for _ in 0..<3 { groverMark(); await wait(); groverAmplify(); await wait() }
            case .period: wrap = Float(period.r)
            case .lattice: for i in 0..<3 { bump(i, targetCoefs[i]) }
            case .bases: scramble = Self.scrambleMax
            case .reduce: while !reduced { reduceStep(); await wait() }
            case .lwe: guess = secret
            case .encrypt: send(60); encNoise = 4; send(60)
            case .survive: quantumAttacker = true
            }
        }
    }
    #endif

    // MARK: - Animation

    private func stopAnim() {
        anim?.cancel()
        anim = nil
        busy = false
    }

    /// Drives `body` from 0 to 1 with an ease, redrawing the scene each frame.
    private func tween(_ seconds: Double, _ body: @escaping (Float) -> Void, done: @escaping () -> Void = {}) {
        anim?.cancel()
        busy = true
        anim = Task { [weak self] in
            let clock = ContinuousClock()
            let start = clock.now
            while true {
                let t = min(1, Float((clock.now - start) / .seconds(seconds)))
                body(t * t * (3 - 2 * t))
                self?.touch()
                if t >= 1 { break }
                try? await Task.sleep(for: .milliseconds(16))
                if Task.isCancelled { return }
            }
            done()
            self?.busy = false
            self?.touch()
        }
    }
}
