import SwiftUI
import RealityKit

/// 04 Quantum Lab: a guided course. The lesson card floats to the left, the idea is drawn to the right.
struct QuantumRoomView: View {
    @Environment(AppModel.self) private var model
    @State private var scene = QuantumScene()

    var body: some View {
        let quantum = model.quantum
        RealityView { content, attachments in
            content.add(scene.world)
            if let hud = attachments.entity(for: "hud") {
                hud.position = [-0.52, 1.1, -0.85]
                scene.world.addChild(hud)
                hud.faceViewer()
            }
            scene.sync(quantum)
        } update: { _, _ in
            _ = quantum.revision
            scene.sync(quantum)
        } attachments: {
            Attachment(id: "hud") { QuantumHUD(q: quantum) }
        }
        .gesture(
            // Grab the Bloch arrow tip in lessons 01–03 and point it anywhere.
            DragGesture(minimumDistance: 0)
                .targetedToEntity(scene.grab)
                .onChanged { value in
                    let p = value.convert(value.location3D, from: .local, to: scene.rootEntity)
                    quantum.grabArrow(scene.blochDirection(fromRoot: p))
                }
        )
        .returnsToConsole(.quantum)
    }
}
