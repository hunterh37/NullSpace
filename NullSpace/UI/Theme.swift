import SwiftUI

extension Font {
    static func mono(_ size: CGFloat, _ weight: Font.Weight = .regular) -> Font {
        .system(size: size, weight: weight, design: .monospaced)
    }
}

/// Black panel with a hairline white border. The only surface style in the app.
struct Panel: ViewModifier {
    var radius: CGFloat = 28
    func body(content: Content) -> some View {
        content
            .background(Color.black, in: RoundedRectangle(cornerRadius: radius, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: radius, style: .continuous)
                    .strokeBorder(Color.white.opacity(0.22), lineWidth: 1)
            )
    }
}

extension View {
    func panel(radius: CGFloat = 28) -> some View { modifier(Panel(radius: radius)) }
}

/// Outline button; inverts to white-on-black when `filled`.
struct MonoButton: ButtonStyle {
    var filled = false
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.mono(15, .semibold))
            .tracking(1.5)
            .padding(.horizontal, 18)
            .padding(.vertical, 11)
            .foregroundStyle(filled ? Color.black : Color.white)
            .background(filled ? Color.white : Color.clear, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Color.white.opacity(filled ? 0 : 0.5), lineWidth: 1))
            .opacity(configuration.isPressed ? 0.6 : 1)
            .contentShape(.hoverEffect, RoundedRectangle(cornerRadius: 12, style: .continuous))
            .hoverEffect(.highlight)
    }
}

/// Segmented two-or-more-way switch, monochrome.
struct MonoToggle<T: Hashable>: View {
    let options: [(T, String)]
    @Binding var value: T

    var body: some View {
        HStack(spacing: 0) {
            ForEach(options, id: \.0) { opt in
                Button { value = opt.0 } label: {
                    Text(opt.1)
                        .font(.mono(13, .semibold))
                        .tracking(1.2)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 9)
                        .frame(maxWidth: .infinity)
                        .foregroundStyle(value == opt.0 ? Color.black : Color.white.opacity(0.7))
                        .background(value == opt.0 ? Color.white : Color.clear, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                        .contentShape(.hoverEffect, RoundedRectangle(cornerRadius: 9, style: .continuous))
                        .hoverEffect(.highlight)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(3)
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Color.white.opacity(0.3), lineWidth: 1))
    }
}

/// A big number with a tiny caption.
struct Stat: View {
    let value: String
    let label: String
    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(value).font(.mono(30, .light)).monospacedDigit()
            Text(label).font(.mono(10, .semibold)).tracking(1.5).foregroundStyle(.white.opacity(0.5))
        }
    }
}

struct Hairline: View {
    var body: some View { Rectangle().fill(Color.white.opacity(0.15)).frame(height: 1) }
}

struct Caption: View {
    let text: String
    init(_ text: String) { self.text = text }
    var body: some View {
        Text(text.uppercased()).font(.mono(10, .semibold)).tracking(2).foregroundStyle(.white.opacity(0.45))
    }
}

/// Severity → monochrome weight. Higher severity = brighter, heavier.
enum Severity: String, CaseIterable {
    case critical, high, medium, low
    init(_ s: String) { self = Severity(rawValue: s.lowercased()) ?? .low }
    var white: CGFloat {
        switch self { case .critical: 1; case .high: 0.85; case .medium: 0.6; case .low: 0.4 }
    }
    var glyph: String {
        switch self { case .critical: "■■■■"; case .high: "■■■□"; case .medium: "■■□□"; case .low: "■□□□" }
    }
}
