import SwiftUI

/// Leaves the immersive space; the console comes back on its own (see `ReturnsToConsole`).
struct ExitButton: View {
    @Environment(\.dismissImmersiveSpace) private var dismissSpace
    var body: some View {
        Button("EXIT") { Task { await dismissSpace() } }
            .buttonStyle(MonoButton(filled: true))
    }
}

/// When a space closes (EXIT, Digital Crown, or switching), bring the console window back.
struct ReturnsToConsole: ViewModifier {
    let mode: Mode
    @Environment(AppModel.self) private var model
    @Environment(\.openWindow) private var openWindow

    func body(content: Content) -> some View {
        content.onDisappear {
            if model.active == mode { model.active = nil }
            openWindow(id: "console")
        }
    }
}

extension View {
    func returnsToConsole(_ mode: Mode) -> some View { modifier(ReturnsToConsole(mode: mode)) }
}
