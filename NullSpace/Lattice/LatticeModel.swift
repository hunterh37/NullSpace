import simd
import Observation

/// A 3-D toy of lattice cryptography (the idea under ML-KEM / Kyber).
///
/// The same lattice has a short, near-orthogonal basis (the private key) and a long,
/// skewed one (the public key). A ciphertext is a lattice point plus small noise.
/// Rounding with the private basis snaps back to the secret; with the public basis it misses.
@Observable
@MainActor
final class LatticeModel {
    enum Key: String { case privateKey, publicKey }

    var key: Key = .privateKey { didSet { revision += 1 } }
    var noise: Float = 0.05 { didSet { revision += 1 } }
    var reveal = false { didSet { revision += 1 } }
    private(set) var revision = 0

    let spacing: Float = 0.2

    /// Private basis: short and nearly orthogonal (columns are basis vectors).
    let good: simd_float3x3
    /// Public basis: the same lattice, through a unimodular scramble (det = 1).
    let bad: simd_float3x3

    private(set) var secretCoeffs = SIMD3<Int32>(1, -1, 0)
    private(set) var errorDir = simd_normalize(SIMD3<Float>(0.6, 0.5, -0.4))

    init() {
        let s: Float = 0.2
        good = simd_float3x3(columns: (
            SIMD3(1.0, 0.08, -0.05) * s,
            SIMD3(0.06, 1.0, 0.1) * s,
            SIMD3(-0.04, 0.07, 1.0) * s))
        let u = simd_float3x3(columns: ([2, 3, 1], [1, 2, 1], [1, 1, 1]))
        bad = good * u
        newChallenge()
    }

    var basis: simd_float3x3 { key == .privateKey ? good : bad }
    var secret: SIMD3<Float> { good * SIMD3<Float>(secretCoeffs) }
    var target: SIMD3<Float> { secret + errorDir * noise }

    /// Babai rounding: express the target in basis coordinates, round, map back.
    func babai(_ b: simd_float3x3) -> SIMD3<Float> {
        b * (b.inverse * target).rounded(.toNearestOrEven)
    }

    var guess: SIMD3<Float> { babai(basis) }
    var recovered: Bool { simd_distance(guess, secret) < 0.001 }
    var missBy: Float { simd_distance(guess, secret) }

    func basisLengths(_ b: simd_float3x3) -> [Float] {
        [simd_length(b.columns.0), simd_length(b.columns.1), simd_length(b.columns.2)]
    }

    /// Orthogonality defect: 1 for a perfect cube, grows as the basis gets skewed.
    func defect(_ b: simd_float3x3) -> Float {
        basisLengths(b).reduce(1, *) / abs(b.determinant)
    }

    func newChallenge() {
        secretCoeffs = SIMD3(Int32.random(in: -2...2), Int32.random(in: -1...1), Int32.random(in: -2...1))
        let u = Float.random(in: -1...1), th = Float.random(in: 0..<(2 * .pi)), r = sqrt(1 - u * u)
        errorDir = SIMD3(r * cos(th), u, r * sin(th))
        reveal = false
        revision += 1
    }
}
