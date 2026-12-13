import SwiftUI

struct LatticeHUD: View {
    @Bindable var lattice: LatticeModel

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            Text("LATTICE ROOM").font(.mono(20, .bold)).tracking(4)
            HStack(alignment: .firstTextBaseline) {
                Text(lattice.key == .privateKey ? "PRIVATE KEY" : "PUBLIC KEY").font(.mono(15, .semibold)).tracking(1.5)
                Spacer()
                Text(String(format: "skew %.1f×", lattice.defect(lattice.basis))).font(.mono(13)).opacity(0.6)
            }
            Hairline()
            HStack(spacing: 14) {
                Text(lattice.recovered ? "✓" : "✗").font(.mono(40, .light))
                VStack(alignment: .leading, spacing: 4) {
                    Text(lattice.recovered ? "SECRET RECOVERED" : "DECRYPTION FAILED").font(.mono(15, .bold)).tracking(1.2)
                    Text(lattice.recovered
                         ? "Rounding with this basis snapped the ciphertext back to the secret point."
                         : String(format: "Rounding landed %.0f cm from the secret, on the wrong lattice point.", lattice.missBy * 100))
                        .font(.mono(12)).lineSpacing(3).foregroundStyle(.white.opacity(0.7))
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            Hairline()
            Text(lattice.key == .privateKey
                 ? "Short, square basis vectors: every point's neighbourhood is a tidy cube, so the nearest point is obvious."
                 : "Same points, long slanted basis: the cell is a sliver, and rounding inside it lands somewhere else. Only the private key holder decrypts.")
                .font(.mono(13)).lineSpacing(4).foregroundStyle(.white.opacity(0.85))
                .fixedSize(horizontal: false, vertical: true)
            Text("This room has 3 dimensions. ML-KEM-768 uses 768. Shor's algorithm breaks RSA by finding a period; there is no known period to find here.")
                .font(.mono(11)).lineSpacing(3).foregroundStyle(.white.opacity(0.45))
                .fixedSize(horizontal: false, vertical: true)
            Hairline()
            MonoToggle(options: [(LatticeModel.Key.privateKey, "PRIVATE"), (.publicKey, "PUBLIC")], value: $lattice.key)
            HStack {
                Caption("Noise")
                Slider(value: $lattice.noise, in: 0.01...0.14).tint(.white)
                Text(String(format: "%2.0f cm", lattice.noise * 100)).font(.mono(12)).monospacedDigit().frame(width: 48)
            }
            HStack(spacing: 10) {
                Button("NEW") { lattice.newChallenge() }.buttonStyle(MonoButton())
                Button(lattice.reveal ? "HIDE" : "REVEAL") { lattice.reveal.toggle() }.buttonStyle(MonoButton())
                Spacer()
                ExitButton()
            }
        }
        .padding(30)
        .frame(width: 430, alignment: .leading)
        .foregroundStyle(.white)
        .panel()
    }
}

struct LatticeControls: View {
    @Bindable var lattice: LatticeModel

    var body: some View {
        HStack(alignment: .top, spacing: 50) {
            VStack(alignment: .leading, spacing: 26) {
                VStack(alignment: .leading, spacing: 10) {
                    Caption("Decrypt with")
                    MonoToggle(options: [(LatticeModel.Key.privateKey, "PRIVATE · SHORT"), (.publicKey, "PUBLIC · LONG")], value: $lattice.key)
                        .frame(width: 420)
                }
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        Caption("Noise")
                        Spacer()
                        Text(String(format: "%.0f cm", lattice.noise * 100)).font(.mono(13)).monospacedDigit()
                    }
                    Slider(value: $lattice.noise, in: 0.01...0.14).tint(.white).frame(width: 420)
                }
                HStack(spacing: 12) {
                    Button("NEW CIPHERTEXT") { lattice.newChallenge() }.buttonStyle(MonoButton(filled: true))
                    Button(lattice.reveal ? "HIDE SECRET" : "REVEAL SECRET") { lattice.reveal.toggle() }.buttonStyle(MonoButton())
                }
            }
            VStack(alignment: .leading, spacing: 14) {
                Caption("How to read the room")
                step("1", "Every grey dot is a lattice point. Both keys describe exactly these dots.")
                step("2", "The pulsing sphere is a ciphertext: a secret point nudged by noise.")
                step("3", "The cube is where rounding with the chosen key lands.")
                step("4", "Push noise past half a cell and even the private key fails. That margin is what the parameter sets tune.")
            }
            .frame(maxWidth: 380)
        }
    }

    private func step(_ n: String, _ t: String) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Text(n).font(.mono(12, .bold)).frame(width: 22, height: 22)
                .overlay(Circle().strokeBorder(.white.opacity(0.5), lineWidth: 1))
            Text(t).font(.mono(13)).lineSpacing(3).foregroundStyle(.white.opacity(0.75))
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}
