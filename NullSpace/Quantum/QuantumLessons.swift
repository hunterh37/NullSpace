import Foundation

/// The curriculum: fifteen small steps from one qubit to post-quantum lattices.
/// Each lesson is one idea, one thing to try, and one takeaway that unlocks when you do it.
enum Lesson: Int, CaseIterable, Identifiable {
    case qubit, measure, phase, gates, interference, entangle
    case register, grover, period
    case lattice, bases, reduce, lwe, encrypt, survive

    var id: Int { rawValue }
    var number: String { String(format: "%02d", rawValue + 1) }

    enum Part: String, CaseIterable {
        case qubits = "PART I · QUBITS"
        case algorithms = "PART II · ALGORITHMS"
        case lattices = "PART III · LATTICES"

        /// Why this part exists, in a few words.
        var purpose: String {
            switch self {
            case .qubits: "How a qubit really works"
            case .algorithms: "How that breaks today's locks"
            case .lattices: "The locks that survive"
            }
        }
    }

    var part: Part {
        switch self {
        case .qubit, .measure, .phase, .gates, .interference, .entangle: .qubits
        case .register, .grover, .period: .algorithms
        case .lattice, .bases, .reduce, .lwe, .encrypt, .survive: .lattices
        }
    }

    var title: String {
        switch self {
        case .qubit: "ONE QUBIT"
        case .measure: "LOOKING CHANGES IT"
        case .phase: "THE HIDDEN DIAL"
        case .gates: "GATES ARE ROTATIONS"
        case .interference: "TWO PATHS, ONE PARTICLE"
        case .entangle: "ENTANGLEMENT"
        case .register: "DOUBLING"
        case .grover: "GROVER'S SEARCH"
        case .period: "SHOR'S TRICK"
        case .lattice: "A LATTICE"
        case .bases: "SAME DOTS, OTHER ARROWS"
        case .reduce: "FIND THE SHORT ARROWS"
        case .lwe: "HIDE IT WITH NOISE"
        case .encrypt: "SEND ONE BIT"
        case .survive: "WHAT SURVIVES"
        }
    }

    /// The idea, in three sentences or fewer.
    var body: String {
        switch self {
        case .qubit:
            "A bit is a switch: 0 or 1. A qubit is an arrow on a sphere. Straight up is 0, straight down is 1, and anywhere in between is a blend of both, called a superposition."
        case .measure:
            "You can never read the arrow itself. Measuring forces a yes/no answer: the arrow snaps to a pole, and the closer it was to that pole, the more likely it lands there."
        case .phase:
            "The arrow can also swing around the equator. That angle is called phase. Measuring up/down cannot see it, the odds stay 50/50. Measuring sideways can."
        case .gates:
            "A quantum gate turns the sphere. X flips top and bottom. Z spins the phase half a turn. H swaps the pole with the equator, so it turns a plain 0 into an even blend."
        case .interference:
            "A splitter is an H gate for a path: one photon takes both routes at once. Each route carries an amplitude, a small arrow whose length squared is the odds. Where the routes meet, the arrows add: aligned they build up, opposite they cancel."
        case .entangle:
            "Two qubits have four possible answers: 00, 01, 10, 11. Each answer gets its own amplitude: pillar height is its size, the dial on top is its phase. Put A in a blend, then let A decide whether B flips (CNOT). The pair now shares one state that neither qubit holds alone."
        case .register:
            "One qubit has two amplitudes, one for 0 and one for 1. Every qubit you add doubles the count: 10 qubits hold 1,024, and 300 hold more than there are atoms in the visible universe. Here every qubit has had an H, so every answer is equally likely. One row, ringed, is the answer you want."
        case .grover:
            "One item in this list is marked. MARK flips the sign of its amplitude, a phase flip you cannot see by measuring. AMPLIFY mirrors every amplitude about the average, which turns that hidden flip into height."
        case .period:
            "Multiply by the same number again and again, keeping only the remainder: the values repeat with a hidden period. Know that period and school arithmetic factors N. Each dot is one step: its height is the value, and WRAP sets how many steps fit around the ring."
        case .lattice:
            "Shor needs a hidden period, so the replacement locks use math that has none. Take three arrows in space. Add and subtract whole copies of them, never fractions. Every place you can reach is a lattice point, and the arrows are called a basis."
        case .bases:
            "Many different bases build the exact same lattice. Add one arrow to another and the dots do not move, but the arrows grow long and nearly parallel."
        case .reduce:
            "Now go backwards: given only long arrows, recover short ones. Each REDUCE step subtracts one arrow from another when that makes it shorter. The faint ball marks the shortest arrow that exists."
        case .lwe:
            "Arithmetic on a 23-hour clock bends a straight line into a winding around a donut. The secret is how many times it winds. Each dot is a public sample: a point on the secret winding, nudged by noise."
        case .encrypt:
            "To send a bit, add it to a noisy sample: nothing for 0, half the clock for 1. The receiver uses the secret to subtract the winding. What is left is the bit plus a little noise, and rounding cleans it up."
        case .survive:
            "Tower height is the work needed to break each lock, in bits. One more bit doubles the work. RSA and elliptic curves rest on a hidden period. AES and lattices do not."
        }
    }

    /// The one thing to do.
    var task: String {
        switch self {
        case .qubit: "Grab the arrow tip (or drag TILT) until the qubit is exactly half 0 and half 1."
        case .measure: "Grab the arrow to pick a tilt, then measure 100 fresh copies and compare the tally with the odds."
        case .phase: "Switch to SIDEWAYS, then swing the arrow round the equator (or turn PHASE) until the result is certain."
        case .gates: "Start at 0 and reach 1 without pressing X."
        case .interference: "Turn PHASE until detector B goes completely dark."
        case .entangle: "Press H, then CNOT, then measure 20 fresh pairs."
        case .register: "With 1 to 3 qubits, measure until you land on the ringed answer. Then slide to 10 qubits and try ten shots."
        case .grover: "Alternate MARK and AMPLIFY until the marked item is over 90% likely."
        case .period: "Change WRAP until the tangle collapses into one clean column per step of the period."
        case .lattice: "Use the steppers to walk to the ringed target."
        case .bases: "Push SCRAMBLE to the maximum and watch the dots."
        case .reduce: "Press REDUCE until no step helps."
        case .lwe: "Slide GUESS until your winding threads the dots. Then raise NOISE and watch wrong guesses catch dots too."
        case .encrypt: "Send a few bits, then raise NOISE until decryption starts to fail."
        case .survive: "Hand the attacker a quantum computer."
        }
    }

    /// What it meant, shown once the task is done.
    var insight: String {
        switch self {
        case .qubit:
            "On the equator the qubit is not secretly 0 or 1. It is a different kind of state, and the bars are only the odds of what you will see when you look."
        case .measure:
            "One measurement gives one bit and destroys the rest. A quantum algorithm is a way of steering the arrow so that the one bit you get is the answer."
        case .phase:
            "Phase is invisible until you compare it with something. Every quantum speedup lives in this hidden dial."
        case .gates:
            "H, Z, H did the job of X. The H gates turned an invisible phase flip into a visible bit flip. Remember that trick: Grover and Shor are both built from it."
        case .interference:
            "Now block one path: B lights up again. Removing a route made an outcome more likely. Ordinary probabilities can never do that. Arrows that cancel can."
        case .entangle:
            "Each qubit alone is a coin flip (its arrow shrank to nothing), yet the two always agree. Agreeing alone could be pre-arranged, like two sealed envelopes. Entangled pairs stay correlated at every measuring angle, more strongly than any pre-written answers allow. That is Bell's theorem, and experiments confirm it."
        case .register:
            "Small register: a few tries. Ten qubits: one chance in 1,024 per shot, so ten shots almost always miss. All that room, and measuring still hands back one random row. A quantum computer does not try every answer at once. It needs interference to make the right answer loud, and that is the next step."
        case .grover:
            "About √N rounds instead of N/2 checks. Keep going and it overshoots, because this is a rotation. A square-root speedup weakens a cipher. Doubling the key length undoes it."
        case .period:
            "A quantum computer tests every wrap at once and lets the wrong ones cancel. That is the quantum Fourier transform, the heart of Shor's algorithm. RSA and elliptic curves both fall to it."
        case .lattice:
            "Walking to a lattice point is easy: just add. The hard questions run backwards. Which point is nearest to an arbitrary spot? What is the shortest arrow?"
        case .bases:
            "Short, square arrows are a good map of the lattice. Long, slanted ones are a terrible map of the same place. Lattice cryptography publishes a bad map and keeps a short arrow secret."
        case .reduce:
            "Three dimensions took a handful of steps. Every extra dimension multiplies the work. At 700+ dimensions the best known methods, quantum included, would outlast the universe. There is no period here for Shor to find."
        case .lwe:
            "Without noise, a single dot gives away the secret by division. With noise you must find the winding nearest to all the dots, which is the nearest-lattice-point problem in disguise. 23 guesses here. ML-KEM-768 hides 768 secret numbers on a clock of 3,329. This is Learning With Errors."
        case .encrypt:
            "Noise is the lock: more makes attacks harder, too much breaks decryption. Real settings sit in the gap. ML-KEM-768 fails less than once in 2^164 messages. Switch to EAVESDROPPER to see what everyone else gets."
        case .survive:
            "Shor flattens anything built on a period. Grover only halves the bits. Lattices keep standing, which is why ML-KEM (FIPS 203, born as Kyber) already guards key exchange in Chrome, Firefox, Signal and iMessage."
        }
    }

    /// A few words for the syllabus list.
    var short: String {
        switch self {
        case .qubit: "An arrow on a sphere"
        case .measure: "Collapse and odds"
        case .phase: "The angle you can't see"
        case .gates: "X, Z, H as rotations"
        case .interference: "Arrows that cancel"
        case .entangle: "One state, two qubits"
        case .register: "2^n amplitudes"
        case .grover: "Square-root search"
        case .period: "Periods break RSA"
        case .lattice: "Whole-number steps"
        case .bases: "Good map, bad map"
        case .reduce: "The shortest vector"
        case .lwe: "Learning With Errors"
        case .encrypt: "Encrypt, decrypt, fail"
        case .survive: "Shor vs lattices"
        }
    }
}
