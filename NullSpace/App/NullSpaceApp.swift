import SwiftUI

@main
struct NullSpaceApp: App {
    @State private var model = AppModel()

    init() {
        MotionSystem.register()
    }

    var body: some Scene {
        WindowGroup(id: "console") {
            ConsoleView()
                .environment(model)
        }
        .windowStyle(.plain)
        .defaultSize(width: 1120, height: 700)
        .windowResizability(.contentSize)

        ImmersiveSpace(id: Mode.sky.rawValue) {
            PacketSkyView().environment(model)
        }
        .immersionStyle(selection: $model.style, in: .mixed, .full)

        ImmersiveSpace(id: Mode.city.rawValue) {
            VulnCityView().environment(model)
        }
        .immersionStyle(selection: $model.style, in: .mixed, .full)

        ImmersiveSpace(id: Mode.lattice.rawValue) {
            LatticeRoomView().environment(model)
        }
        .immersionStyle(selection: $model.style, in: .mixed, .full)

        ImmersiveSpace(id: Mode.quantum.rawValue) {
            QuantumRoomView().environment(model)
        }
        .immersionStyle(selection: $model.style, in: .mixed, .full)
    }
}
