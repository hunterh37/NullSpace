import SwiftUI
import RealityKit

struct VulnCityView: View {
    @Environment(AppModel.self) private var model
    @State private var scene = CityScene()

    var body: some View {
        let city = model.city
        RealityView { content, attachments in
            content.add(scene.world)
            if let hud = attachments.entity(for: "hud") {
                scene.hud = hud
                scene.world.addChild(hud)
            }
            if let inspector = attachments.entity(for: "inspector") {
                scene.inspector = inspector
                scene.world.addChild(inspector)
            }
            scene.sync(city)
        } update: { _, _ in
            _ = city.revision
            _ = city.selectedPath
            _ = city.streetLevel
            scene.sync(city)
        } attachments: {
            Attachment(id: "hud") { CityHUD(city: city, host: model.agentHost) }
            Attachment(id: "inspector") { CityInspector(city: city) }
        }
        .gesture(
            SpatialTapGesture().targetedToAnyEntity().onEnded { value in
                if let e = value.entity.ancestor(named: "bldg:") {
                    let path = String(e.name.dropFirst(5))
                    city.selectedPath = city.selectedPath == path ? nil : path
                }
            }
        )
        .returnsToConsole(.city)
    }
}

@MainActor
final class CityScene {
    let world = Entity()
    var hud: Entity?
    var inspector: Entity?

    private let table = Entity()
    private var buildings: [String: Entity] = [:]
    private var tops: [String: SIMD3<Float>] = [:]
    private var builtRevision = -1
    private var builtStreet: Bool?
    private let marker = Entity()
    private var extent: Float = 1

    // Layout constants (meters, table scale).
    private let cell: Float = 0.05
    private let footprint: Float = 0.034
    private let street: Float = 0.07

    func sync(_ city: CityModel) {
        if builtRevision != city.revision {
            builtRevision = city.revision
            rebuild(city)
            builtStreet = nil
        }
        if builtStreet != city.streetLevel {
            builtStreet = city.streetLevel
            place(street: city.streetLevel)
        }
        if let p = city.selectedPath, let top = tops[p] {
            marker.position = top + [0, 0.05, 0]
            marker.isEnabled = true
        } else {
            marker.isEnabled = false
        }
    }

    /// Table: a model on a plinth in front of you. Street: 6× scale on the floor, you stand in it.
    private func place(street: Bool) {
        let s: Float = street ? 6 : 1
        table.scale = .init(repeating: s)
        table.position = street ? [0, 0, -extent * s * 0.15] : [0, 0.92, -1.2]
        let anchor: SIMD3<Float> = street ? [0, 1.45, -1.3] : [0, 1.25, -1.25]
        hud?.position = anchor + [-0.62, 0.0, 0.3]
        inspector?.position = anchor + [0.62, 0.0, 0.3]
        hud?.faceViewer()
        inspector?.faceViewer()
    }

    private func rebuild(_ city: CityModel) {
        table.children.removeAll()
        buildings.removeAll()
        tops.removeAll()
        if table.parent == nil { world.addChild(table) }
        guard let report = city.report else { return }

        let byFile = city.findingsByFile
        let files = report.files.sorted { $0.lines > $1.lines }.prefix(700)
        let districts = Dictionary(grouping: files, by: \.district)
            .sorted { $0.value.count > $1.value.count }

        // Shelf-pack square districts into rows.
        var blocks: [(name: String, files: [CityFile], side: Int)] = districts.map { d in
            let sorted = d.value.sorted { (byFile[$0.path]?.count ?? 0, $0.lines) > (byFile[$1.path]?.count ?? 0, $1.lines) }
            return (d.key, sorted, Int(ceil(sqrt(Double(sorted.count)))))
        }
        blocks.sort { $0.side > $1.side }
        let totalArea = blocks.reduce(0) { $0 + Float($1.side * $1.side) * cell * cell + street * Float($1.side) * cell }
        let rowWidth = max(0.6, sqrt(totalArea) * 1.15)

        var x: Float = 0, z: Float = 0, rowDepth: Float = 0
        var placed: [(origin: SIMD2<Float>, block: (name: String, files: [CityFile], side: Int))] = []
        for b in blocks {
            let w = Float(b.side) * cell
            if x > 0 && x + w > rowWidth { x = 0; z += rowDepth + street; rowDepth = 0 }
            placed.append((SIMD2(x, z), b))
            x += w + street
            rowDepth = max(rowDepth, w)
        }
        let width = placed.map { $0.origin.x + Float($0.block.side) * cell }.max() ?? 1
        let depth = z + rowDepth
        let offset = SIMD3<Float>(-width / 2, 0, -depth / 2)
        extent = max(width, depth)

        // Plinth: thin black slab with a hairline outline.
        let pad: Float = 0.06
        let slab = ModelEntity(mesh: .generateBox(width: width + pad * 2, height: 0.012, depth: depth + pad * 2),
                               materials: [Mono.unlit(0.03)])
        slab.position = [0, -0.006, 0]
        table.addChild(slab)
        var edge = MeshBuilder()
        let hw = width / 2 + pad, hd = depth / 2 + pad
        edge.addTube([[-hw, 0.001, -hd], [hw, 0.001, -hd], [hw, 0.001, hd], [-hw, 0.001, hd], [-hw, 0.001, -hd]], radius: 0.0012, sides: 4)
        table.addChild(edge.entity(Mono.unlit(0.6)))

        var outlines = MeshBuilder()
        var beams = MeshBuilder()

        for (origin, b) in placed {
            let w = Float(b.side) * cell
            let o = offset + SIMD3(origin.x, 0, origin.y)
            // District pad + name painted on the ground.
            let padE = ModelEntity(mesh: .generateBox(width: w + 0.012, height: 0.002, depth: w + 0.012), materials: [Mono.unlit(0.09)])
            padE.position = o + [w / 2, 0.001, w / 2]
            table.addChild(padE)
            let label = Label3D.make(b.name == "/" ? "ROOT" : String(b.name.split(separator: "/").last ?? "").uppercased(), size: 0.013, white: 0.6)
            label.position = o + [w / 2, 0.003, w + 0.022]
            label.orientation = simd_quatf(angle: -.pi / 2, axis: [1, 0, 0])
            table.addChild(label)

            for (i, f) in b.files.enumerated() {
                let gx = Float(i % b.side), gz = Float(i / b.side)
                let h = min(0.42, 0.015 + 0.045 * log2(1 + Float(f.lines) / 25))
                let pos = o + [gx * cell + cell / 2, h / 2, gz * cell + cell / 2]
                let fs = byFile[f.path] ?? []
                let worst = fs.map(\.level).max { $0.white < $1.white }

                let bldg = ModelEntity(mesh: .generateBox(width: footprint, height: h, depth: footprint),
                                       materials: [worst.map { Mono.unlit($0.white) as any RealityKit.Material } ?? Mono.solid(0.18)])
                bldg.name = "bldg:" + f.path
                bldg.position = pos
                bldg.components.set(CollisionComponent(shapes: [.generateBox(width: footprint, height: h, depth: footprint)]))
                bldg.components.set(InputTargetComponent())
                bldg.components.set(HoverEffectComponent())
                table.addChild(bldg)
                buildings[f.path] = bldg
                tops[f.path] = pos + [0, h / 2, 0]

                // Clean wire roofline on every safe building so the skyline reads in black & white.
                if worst == nil {
                    let y = h, c = pos - [0, h / 2, 0], r = footprint / 2
                    outlines.addTube([c + [-r, y, -r], c + [r, y, -r], c + [r, y, r], c + [-r, y, r], c + [-r, y, -r]], radius: 0.0005, sides: 3)
                }
                // Vulnerable: a light beam straight up, taller for worse findings.
                if let worst {
                    let top = pos + [0, h / 2, 0]
                    beams.addLine(top, top + [0, 0.05 + 0.12 * Float(worst.white), 0], radius: 0.0009)
                    if worst == .critical {
                        let halo = ModelEntity(mesh: .generateSphere(radius: 0.006), materials: [Mono.unlit(1)])
                        halo.position = top + [0, 0.05 + 0.12, 0]
                        halo.components.set(PulseComponent(amount: 0.5, rate: 3.5, phase: Float(i)))
                        table.addChild(halo)
                    }
                }
            }
        }
        table.addChild(outlines.entity(Mono.unlit(0.45)))
        table.addChild(beams.entity(Mono.unlit(1, alpha: 0.85)))

        // Taint flows: arches from source to sink with packets riding them.
        for flow in report.flows {
            guard let a = tops[flow.from], let b = tops[flow.to], a != b else { continue }
            let path = Geo.arch(from: a, to: b, height: 0.12 + simd_distance(a, b) * 0.25)
            var mb = MeshBuilder()
            mb.addTube(path, radius: 0.0012, sides: 5)
            table.addChild(mb.entity(Mono.unlit(0.9, alpha: 0.9)))
            for k in 0..<2 {
                let p = ModelEntity(mesh: .generateSphere(radius: 0.003), materials: [Mono.unlit(1)])
                p.components.set(TravelComponent(path: path, speed: 0.35, t: Float(k) * 0.5))
                table.addChild(p)
            }
        }

        // Selection marker: a downward chevron hovering above the picked building.
        marker.children.removeAll()
        var chev = MeshBuilder()
        chev.addTube([[-0.012, 0.012, 0], [0, 0, 0], [0.012, 0.012, 0]], radius: 0.0012, sides: 4)
        let c = chev.entity(Mono.unlit(1))
        c.components.set(SpinComponent(speed: 1.5))
        marker.addChild(c)
        marker.isEnabled = false
        table.addChild(marker)
    }
}
