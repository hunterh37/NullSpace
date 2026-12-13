import SwiftUI

/// The in-space lesson card: what this step is, one thing to try, a couple of controls, NEXT.
struct QuantumHUD: View {
    @Bindable var q: QuantumModel
    @Environment(\.dismissImmersiveSpace) private var dismissSpace

    var body: some View {
        let lesson = q.lesson
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .firstTextBaseline) {
                Text("QUANTUM LAB").font(.mono(18, .bold)).tracking(4)
                Spacer()
                Text("\(lesson.number) / \(Lesson.allCases.count)").font(.mono(13)).monospacedDigit().opacity(0.6)
            }
            progress
            VStack(alignment: .leading, spacing: 8) {
                Caption(lesson.part.rawValue)
                Text(lesson.title).font(.mono(23, .bold)).tracking(1.5)
                Text(lesson.body)
                    .font(.mono(13)).lineSpacing(4).foregroundStyle(.white.opacity(0.82))
                    .fixedSize(horizontal: false, vertical: true)
            }
            Hairline()
            HStack(alignment: .top, spacing: 12) {
                Text(q.isDone ? "✓" : "?")
                    .font(.mono(13, .bold))
                    .frame(width: 24, height: 24)
                    .foregroundStyle(q.isDone ? Color.black : Color.white)
                    .background(q.isDone ? Color.white : Color.clear, in: Circle())
                    .overlay(Circle().strokeBorder(.white.opacity(0.6), lineWidth: 1))
                VStack(alignment: .leading, spacing: 3) {
                    Caption(q.isDone ? "Done" : "Try it")
                    Text(lesson.task).font(.mono(14, .semibold)).lineSpacing(3)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            LessonControls(q: q)
            if q.isDone {
                Text(lesson.insight)
                    .font(.mono(12.5)).lineSpacing(4)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(14)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(.white.opacity(0.45), lineWidth: 1))
                    .transition(.opacity)
                if q.isLast {
                    Text("COURSE COMPLETE · \(q.completed.count) OF \(Lesson.allCases.count) STEPS DONE. Next: exit and enter 03 LATTICE ROOM to stand inside a lattice and decrypt with a good and a bad basis.")
                        .font(.mono(12, .semibold)).lineSpacing(4)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            Hairline()
            HStack(spacing: 10) {
                Button("BACK") { q.back() }
                    .buttonStyle(MonoButton())
                    .disabled(q.step == 0)
                    .opacity(q.step == 0 ? 0.35 : 1)
                Button("EXIT") { Task { await dismissSpace() } }
                    .buttonStyle(MonoButton())
                Spacer()
                Button {
                    q.next()
                } label: {
                    Text(q.isLast ? "RESTART" : "NEXT  →").frame(minWidth: 96)
                }
                .buttonStyle(MonoButton(filled: q.isDone))
            }
        }
        .padding(28)
        .frame(width: 480, alignment: .leading)
        .foregroundStyle(.white)
        .panel()
        .animation(.easeOut(duration: 0.35), value: q.isDone)
    }

    private var progress: some View {
        HStack(spacing: 4) {
            ForEach(Lesson.allCases) { l in
                RoundedRectangle(cornerRadius: 2)
                    .fill(Color.white.opacity(l.rawValue == q.step ? 1 : q.completed.contains(l.rawValue) ? 0.6 : 0.16))
                    .frame(height: l.rawValue == q.step ? 6 : 3)
                    .frame(maxWidth: .infinity)
            }
        }
        .frame(height: 6)
    }
}

// MARK: - Per-lesson controls

/// The two or three knobs each lesson needs, and the numbers worth watching.
struct LessonControls: View {
    @Bindable var q: QuantumModel

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            switch q.lesson {
            case .qubit: qubit
            case .measure: measure
            case .phase: phase
            case .gates: gates
            case .interference: interference
            case .entangle: entangle
            case .register: register
            case .grover: grover
            case .period: period
            case .lattice: lattice
            case .bases: bases
            case .reduce: reduce
            case .lwe: lwe
            case .encrypt: encrypt
            case .survive: survive
            }
        }
    }

    // MARK: Part I

    @ViewBuilder private var qubit: some View {
        Knob("Tilt", value: $q.theta, in: 0...Float.pi, show: degrees(q.theta))
        Readouts([("CHANCE OF 0", pct(q.p0)), ("CHANCE OF 1", pct(1 - q.p0))])
    }

    @ViewBuilder private var measure: some View {
        Knob("Tilt", value: $q.theta, in: 0...Float.pi, show: degrees(q.theta))
        HStack(spacing: 10) {
            Button("MEASURE") { q.measure(1) }.buttonStyle(MonoButton(filled: true))
            Button("× 100") { q.measure(100) }.buttonStyle(MonoButton())
            Button("CLEAR") { q.clearShots() }.buttonStyle(MonoButton())
        }
        let total = q.shots[0] + q.shots[1]
        Readouts([
            ("PREDICTED 1", pct(1 - q.p0)),
            ("OBSERVED 1", total == 0 ? "–" : pct(Float(q.shots[1]) / Float(total))),
            ("SHOTS", "\(total)"),
        ])
        Note("Every shot measures a fresh copy of the same arrow. Moving TILT clears the tally.", dim: true)
    }

    @ViewBuilder private var phase: some View {
        Knob("Phase", value: $q.phi, in: 0...(2 * Float.pi), show: degrees(q.phi))
        Labeled("Measure") {
            MonoToggle(options: [(false, "UP / DOWN"), (true, "SIDEWAYS")], value: $q.sideways)
        }
        if q.sideways {
            Readouts([("CHANCE OF +", pct(q.pPlus)), ("CHANCE OF −", pct(1 - q.pPlus))])
        } else {
            Readouts([("CHANCE OF 0", pct(q.p0)), ("CHANCE OF 1", pct(1 - q.p0))])
        }
    }

    @ViewBuilder private var gates: some View {
        HStack(spacing: 10) {
            ForEach(QuantumModel.Gate.allCases, id: \.self) { g in
                Button(g.rawValue) { q.apply(g) }
                    .buttonStyle(MonoButton(filled: g == .h))
                    .disabled(q.busy)
            }
            Spacer()
            Button("RESET") { q.resetGates() }.buttonStyle(MonoButton())
        }
        Note("0" + q.gateLog.map { " → " + $0.rawValue }.joined())
        if q.gateLog.contains(.x) {
            Note("X is off limits here. Press RESET and find another route.")
        }
        Note("S is a quarter turn of phase. Two S make a Z.", dim: true)
    }

    @ViewBuilder private var interference: some View {
        Knob("Phase", value: $q.mzPhase, in: 0...(2 * Float.pi), show: degrees(q.mzPhase))
        Labeled("Paths") {
            MonoToggle(options: [(false, "BOTH OPEN"), (true, "ONE BLOCKED")], value: $q.blocked)
        }
        Readouts([("DETECTOR A", pct(q.pA)), ("DETECTOR B", pct(q.pB))] + (q.blocked ? [("HIT THE BLOCK", "50%")] : []))
    }

    @ViewBuilder private var entangle: some View {
        HStack(spacing: 10) {
            Button("H on A") { q.pair(.hA) }.buttonStyle(MonoButton(filled: true))
            Button("CNOT") { q.pair(.cnot) }.buttonStyle(MonoButton(filled: true))
            Button("X on B") { q.pair(.xB) }.buttonStyle(MonoButton())
            Button("Z on A") { q.pair(.zA) }.buttonStyle(MonoButton())
        }
        .disabled(q.busy)
        HStack(spacing: 10) {
            Button("MEASURE") { q.measurePair(1) }.buttonStyle(MonoButton())
            Button("× 20") { q.measurePair(20) }.buttonStyle(MonoButton())
            Spacer()
            Button("RESET") { q.resetPair() }.buttonStyle(MonoButton())
        }
        Readouts([
            ("LINK", pct(q.concurrence)),
            ("A AND B AGREE", q.pairTotal == 0 ? "–" : "\(q.pairAgree) / \(q.pairTotal)"),
        ])
    }

    // MARK: Part II

    @ViewBuilder private var register: some View {
        Knob("Qubits", value: intBinding({ q.nQubits }, { q.nQubits = max(1, min(10, $0)) }),
             in: 1...10, step: 1, show: "\(q.nQubits)")
        HStack(spacing: 10) {
            Button("MEASURE") { q.measureRegister() }.buttonStyle(MonoButton(filled: true))
            Spacer()
        }
        Readouts([
            ("CHANCE PER SHOT", "1 in \(q.regCount.formatted())"),
            ("YOU GOT", q.regMeasured.map { q.bits($0, width: q.nQubits) } ?? "–"),
            ("HITS", "\(q.regHits) / \(q.regShots)"),
        ])
        if !q.regSmallHit {
            Note("Step 1: keep the register small (3 qubits or fewer) and measure until you hit.", dim: true)
        } else if q.nQubits < 10 {
            Note("Step 2: slide QUBITS to 10, then take \(QuantumModel.bigShots) shots.", dim: true)
        } else if q.regBigShots < QuantumModel.bigShots {
            Note("Shot \(q.regBigShots) of \(QuantumModel.bigShots) at 10 qubits.", dim: true)
        }
    }

    @ViewBuilder private var grover: some View {
        StepRow("List size", "\(q.gCount)", down: { q.gQubits = max(3, q.gQubits - 1) }, up: { q.gQubits = min(6, q.gQubits + 1) })
        HStack(spacing: 10) {
            Button("MARK") { q.groverMark() }.buttonStyle(MonoButton(filled: !q.gFlipped))
            Button("AMPLIFY") { q.groverAmplify() }.buttonStyle(MonoButton(filled: q.gFlipped))
            Spacer()
            Button("RESET") { q.resetGrover() }.buttonStyle(MonoButton())
        }
        .disabled(q.busy)
        Readouts([
            ("FIND CHANCE", pct(q.gProb)),
            ("ROUNDS", "\(q.gRounds) of ~\(q.gOptimal)"),
            ("CLASSICAL", "~\(q.gCount / 2) looks"),
        ])
    }

    @ViewBuilder private var period: some View {
        let c = q.period
        Labeled("Factor") {
            MonoToggle(options: [(0, "N = 15"), (1, "N = 21"), (2, "N = 35")], value: $q.pCase)
        }
        Knob("Wrap", value: $q.wrap, in: 3...14, step: 0.5, show: String(format: "%.1f", q.wrap))
        Note("\(c.a)^x mod \(c.n):  " + q.pSeq.prefix(13).map(String.init).joined(separator: " ") + " …")
        if q.periodFound {
            let f = q.factors
            Note("Period \(c.r). \(c.a)^\(c.r / 2) mod \(c.n) = \(f.half). gcd(\(f.half - 1), \(c.n)) = \(f.p) and gcd(\(f.half + 1), \(c.n)) = \(f.q). So \(c.n) = \(f.p) × \(f.q).")
        } else if q.alignment > 0.99 {
            Note("Stacked, but several steps share each column. Try a larger wrap.", dim: true)
        } else {
            Readouts([("ALIGNED", pct(q.alignment))])
        }
    }

    // MARK: Part III

    @ViewBuilder private var lattice: some View {
        ForEach(0..<3, id: \.self) { i in
            StepRow("Copies of b\(i + 1)", "\(q.coefs[i])", down: { q.bump(i, -1) }, up: { q.bump(i, 1) })
        }
        HStack {
            Note("target = " + formula(q.targetCoefs))
            Spacer()
            Button("NEW TARGET") { q.newTarget() }.buttonStyle(MonoButton())
        }
    }

    @ViewBuilder private var bases: some View {
        let b = q.scrambled(q.scramble)
        Knob("Scramble", value: intBinding({ q.scramble }, { q.scramble = $0 }), in: 0...Float(QuantumModel.scrambleMax), step: 1, show: "\(q.scramble)")
        Readouts([
            ("LONGEST ARROW", cm(q.lengths(b).max() ?? 0)),
            ("SKEW", String(format: "%.1f×", q.skew(b))),
            ("CELL VOLUME", String(format: "%.1f L", q.volume(b) * 1000)),
        ])
        Note("Cell volume never changes: same lattice, different description.", dim: true)
    }

    @ViewBuilder private var reduce: some View {
        HStack(spacing: 10) {
            Button(q.reduced ? "REDUCED" : "REDUCE") { q.reduceStep() }
                .buttonStyle(MonoButton(filled: !q.reduced))
                .disabled(q.busy || q.reduced)
            Button("SCRAMBLE AGAIN") { q.rescramble() }.buttonStyle(MonoButton())
            Spacer()
        }
        Readouts([
            ("SHORTEST SO FAR", cm(q.lengths(q.work).min() ?? 0)),
            ("SHORTEST POSSIBLE", cm(q.lambda1)),
            ("STEPS", "\(q.reduceSteps)"),
        ])
        if let last = q.lastReduce { Note("last move:  " + last) }
    }

    @ViewBuilder private var lwe: some View {
        Knob("Guess", value: intBinding({ q.guess }, { q.guess = $0 }), in: 1...Float(QuantumModel.q - 1), step: 1, show: "\(q.guess)")
        Knob("Noise", value: $q.lweNoise, in: 0...3, show: String(format: "%.1f", q.lweNoise))
        HStack {
            Readouts([("DOTS ON YOUR WINDING", "\(q.lweHits) / \(q.lweA.count)")])
            Button("NEW SECRET") { q.newSecret() }.buttonStyle(MonoButton())
        }
    }

    @ViewBuilder private var encrypt: some View {
        Labeled("Bit") {
            MonoToggle(options: [(0, "SEND 0"), (1, "SEND 1")], value: $q.bit)
        }
        Knob("Noise", value: $q.encNoise, in: 0.3...6, show: String(format: "%.1f", q.encNoise))
        HStack(spacing: 10) {
            Button("SEND") { q.send(1) }.buttonStyle(MonoButton(filled: true))
            Button("× 100") { q.send(100) }.buttonStyle(MonoButton())
            Spacer()
        }
        Labeled("View") {
            MonoToggle(options: [(false, "RECEIVER"), (true, "EAVESDROPPER")], value: $q.eaves)
        }
        Readouts([
            ("SENT", "\(q.sentCount)"),
            ("WRONG", "\(q.sentErrors)"),
            ("FAILURE RATE", q.sentCount == 0 ? "–" : String(format: "%.1f%%", 100 * Float(q.sentErrors) / Float(q.sentCount))),
        ])
    }

    @ViewBuilder private var survive: some View {
        Labeled("Attacker") {
            MonoToggle(options: [(false, "CLASSICAL"), (true, "QUANTUM")], value: $q.quantumAttacker)
        }
        VStack(spacing: 5) {
            ForEach(QuantumModel.locks, id: \.name) { l in
                let bits = q.lockBits(l)
                HStack {
                    Text(l.name).font(.mono(12, .semibold))
                    Spacer()
                    Text(bits < 1 ? "BROKEN" : "2^\(Int(bits.rounded())) work")
                        .font(.mono(12)).monospacedDigit()
                        .foregroundStyle(.white.opacity(bits < 1 ? 1 : 0.7))
                }
            }
        }
    }

    // MARK: Formatting

    private func pct(_ p: Float) -> String { "\(Int((p * 100).rounded()))%" }
    private func degrees(_ r: Float) -> String { "\(Int((r * 180 / .pi).rounded()))°" }
    private func cm(_ m: Float) -> String { String(format: "%.0f cm", m * 100) }

    private func formula(_ c: [Int]) -> String {
        var s = ""
        for i in 0..<3 where c[i] != 0 {
            let k = abs(c[i])
            s += (c[i] < 0 ? (s.isEmpty ? "−" : " − ") : (s.isEmpty ? "" : " + ")) + (k == 1 ? "" : "\(k)·") + "b\(i + 1)"
        }
        return s.isEmpty ? "0" : s
    }

    private func intBinding(_ get: @escaping () -> Int, _ set: @escaping (Int) -> Void) -> Binding<Float> {
        Binding(get: { Float(get()) }, set: { set(Int($0.rounded())) })
    }
}

// MARK: - Small pieces

/// Labelled slider with a live value.
private struct Knob: View {
    let label: String
    @Binding var value: Float
    let range: ClosedRange<Float>
    var step: Float?
    let show: String

    init(_ label: String, value: Binding<Float>, in range: ClosedRange<Float>, step: Float? = nil, show: String) {
        self.label = label
        self._value = value
        self.range = range
        self.step = step
        self.show = show
    }

    var body: some View {
        HStack(spacing: 12) {
            Caption(label).frame(width: 78, alignment: .leading)
            Group {
                if let step {
                    Slider(value: $value, in: range, step: step)
                } else {
                    Slider(value: $value, in: range)
                }
            }
            .tint(.white)
            .background(Capsule().fill(Color.white.opacity(0.14)).frame(height: 6))
            Text(show).font(.mono(13)).monospacedDigit().frame(width: 48, alignment: .trailing)
        }
    }
}

/// Minus / value / plus.
private struct StepRow: View {
    let label: String
    let value: String
    let down: () -> Void
    let up: () -> Void

    init(_ label: String, _ value: String, down: @escaping () -> Void, up: @escaping () -> Void) {
        self.label = label
        self.value = value
        self.down = down
        self.up = up
    }

    var body: some View {
        HStack(spacing: 12) {
            Caption(label)
            Spacer()
            Button("−", action: down).buttonStyle(MonoButton())
            Text(value).font(.mono(20, .semibold)).monospacedDigit().frame(width: 56)
            Button("+", action: up).buttonStyle(MonoButton())
        }
    }
}

private struct Labeled<Content: View>: View {
    let label: String
    @ViewBuilder var content: Content

    init(_ label: String, @ViewBuilder content: () -> Content) {
        self.label = label
        self.content = content()
    }

    var body: some View {
        HStack(spacing: 12) {
            Caption(label).frame(width: 78, alignment: .leading)
            content
        }
    }
}

private struct Readouts: View {
    let items: [(String, String)]
    init(_ items: [(String, String)]) { self.items = items }

    var body: some View {
        HStack(alignment: .top, spacing: 26) {
            ForEach(items, id: \.0) { item in
                VStack(alignment: .leading, spacing: 3) {
                    Text(item.1).font(.mono(21, .light)).monospacedDigit()
                    Text(item.0).font(.mono(9.5, .semibold)).tracking(1.3).foregroundStyle(.white.opacity(0.5))
                }
            }
        }
    }
}

private struct Note: View {
    let text: String
    var dim = false
    init(_ text: String, dim: Bool = false) {
        self.text = text
        self.dim = dim
    }

    var body: some View {
        Text(text)
            .font(.mono(12)).lineSpacing(3)
            .foregroundStyle(.white.opacity(dim ? 0.5 : 0.85))
            .fixedSize(horizontal: false, vertical: true)
    }
}

// MARK: - Console (syllabus)

/// Shown in the console window: the whole course at a glance, tap to choose where to start.
struct QuantumControls: View {
    @Bindable var q: QuantumModel

    var body: some View {
        VStack(alignment: .leading, spacing: 22) {
            HStack(alignment: .top, spacing: 26) {
                ForEach(Lesson.Part.allCases, id: \.self) { part in
                    VStack(alignment: .leading, spacing: 8) {
                        Caption(part.rawValue)
                        Text(part.purpose).font(.mono(12, .semibold)).padding(.bottom, 6)
                        ForEach(Lesson.allCases.filter { $0.part == part }) { l in row(l) }
                    }
                    .frame(maxWidth: .infinity, alignment: .topLeading)
                }
            }
            Text("Fifteen short steps, about a minute each. Each one shows one idea in 3-D, gives you one thing to try, and unlocks the takeaway when you do it. Pick a step to start there, press ENTER, then use NEXT inside the room. Short on time? Steps 05, 08, 09, 13 and 15 tell the whole story.")
                .font(.mono(12)).lineSpacing(4).foregroundStyle(.white.opacity(0.55))
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func row(_ l: Lesson) -> some View {
        let selected = q.step == l.rawValue
        return Button { q.step = l.rawValue } label: {
            HStack(alignment: .top, spacing: 10) {
                Text(q.completed.contains(l.rawValue) ? "✓" : l.number)
                    .font(.mono(11, .bold)).frame(width: 20, alignment: .leading).opacity(0.6)
                VStack(alignment: .leading, spacing: 2) {
                    Text(l.title).font(.mono(11, .semibold)).tracking(0.3).lineLimit(2)
                        .multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
                    Text(l.short).font(.mono(10)).opacity(0.55).lineLimit(1)
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
            .foregroundStyle(selected ? Color.black : Color.white)
            .background(selected ? Color.white : Color.white.opacity(0.0001), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(Color.white.opacity(selected ? 0 : 0.14), lineWidth: 1))
            .contentShape(.hoverEffect, RoundedRectangle(cornerRadius: 10, style: .continuous))
            .hoverEffect(.highlight)
        }
        .buttonStyle(.plain)
    }
}
