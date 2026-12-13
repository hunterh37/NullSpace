import SwiftUI

/// The single window: mode rail on the left, live controls for the selected mode on the right.
struct ConsoleView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.openImmersiveSpace) private var openSpace
    @Environment(\.dismissImmersiveSpace) private var dismissSpace
    @Environment(\.dismissWindow) private var dismissWindow

    var body: some View {
        HStack(spacing: 0) {
            rail
                .frame(width: 360)
            Rectangle().fill(Color.white.opacity(0.15)).frame(width: 1)
            detail
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
        .frame(width: 1120, height: 700)
        .foregroundStyle(.white)
        .panel(radius: 40)
        .task {
            model.sky.start(host: model.agentHost)
            // `-enter sky|city|lattice|quantum` opens a mode at launch (demos, screenshots).
            // `-lesson 7` starts the Quantum Lab at that step.
            let args = ProcessInfo.processInfo.arguments
            if let i = args.firstIndex(of: "-select"), i + 1 < args.count, let mode = Mode(rawValue: args[i + 1]) {
                model.selected = mode
            }
            if let i = args.firstIndex(of: "-lesson"), i + 1 < args.count, let n = Int(args[i + 1]) {
                model.quantum.step = max(0, min(Lesson.allCases.count - 1, n - 1))
            }
            if let i = args.firstIndex(of: "-enter"), i + 1 < args.count, let mode = Mode(rawValue: args[i + 1]) {
                model.selected = mode
                await toggle(mode)
                #if DEBUG
                if args.contains("-play") { model.quantum.debugPlay() }
                #endif
            }
        }
    }

    // MARK: Rail

    private var rail: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 6) {
                Text("NULL SPACE").font(.mono(26, .bold)).tracking(6)
                Text("security, made visible").font(.mono(13)).foregroundStyle(.white.opacity(0.5))
            }
            .padding(.bottom, 26)

            VStack(spacing: 10) {
                ForEach(Mode.allCases) { mode in tile(mode) }
            }

            Spacer()

            VStack(alignment: .leading, spacing: 12) {
                Caption("Agent")
                HStack(spacing: 10) {
                    Circle()
                        .fill(model.sky.live ? Color.white : Color.clear)
                        .overlay(Circle().strokeBorder(.white.opacity(0.7), lineWidth: 1))
                        .frame(width: 9, height: 9)
                    TextField("host:port", text: Bindable(model).agentHost)
                        .font(.mono(14))
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .onSubmit { model.sky.start(host: model.agentHost) }
                }
                Text(model.sky.status).font(.mono(11)).foregroundStyle(.white.opacity(0.45)).lineLimit(2)
                Caption("Surroundings").padding(.top, 8)
                MonoToggle(options: [(true, "VOID"), (false, "ROOM")], value: Bindable(model).void)
            }
        }
        .padding(32)
    }

    private func tile(_ mode: Mode) -> some View {
        let isSelected = model.selected == mode
        let isActive = model.active == mode
        return Button { model.selected = mode } label: {
            HStack(spacing: 16) {
                Image(systemName: mode.symbol).font(.system(size: 22, weight: .light)).frame(width: 30)
                VStack(alignment: .leading, spacing: 3) {
                    Text(mode.index).font(.mono(10, .semibold)).opacity(0.5)
                    Text(mode.title).font(.mono(16, .semibold)).tracking(2)
                }
                Spacer()
                if isActive {
                    Text("LIVE").font(.mono(10, .bold)).tracking(1.5)
                        .padding(.horizontal, 7).padding(.vertical, 3)
                        .overlay(Capsule().strokeBorder(isSelected ? Color.black : Color.white, lineWidth: 1))
                }
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 13)
            .foregroundStyle(isSelected ? Color.black : Color.white)
            .background(isSelected ? Color.white : Color.white.opacity(0.0001), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(Color.white.opacity(isSelected ? 0 : 0.18), lineWidth: 1))
            .contentShape(.hoverEffect, RoundedRectangle(cornerRadius: 16, style: .continuous))
            .hoverEffect(.highlight)
        }
        .buttonStyle(.plain)
    }

    // MARK: Detail

    private var detail: some View {
        let mode = model.selected
        return VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 10) {
                    Text("\(mode.index) / \(mode.title)").font(.mono(34, .bold)).tracking(3)
                    Text(mode.tagline).font(.mono(15)).foregroundStyle(.white.opacity(0.6))
                }
                Spacer()
                Button {
                    Task { await toggle(mode) }
                } label: {
                    Text(model.active == mode ? "EXIT" : "ENTER")
                        .frame(minWidth: 110)
                }
                .buttonStyle(MonoButton(filled: model.active != mode))
                .disabled(model.transitioning)
            }
            .padding(.bottom, 28)

            Hairline().padding(.bottom, 28)

            Group {
                switch mode {
                case .sky: SkyControls(sky: model.sky)
                case .city: CityControls(city: model.city, host: model.agentHost)
                case .lattice: LatticeControls(lattice: model.lattice)
                case .quantum: QuantumControls(q: model.quantum)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
        .padding(40)
    }

    private func toggle(_ mode: Mode) async {
        model.transitioning = true
        defer { model.transitioning = false }
        if model.active == mode {
            await dismissSpace()
            model.active = nil
            return
        }
        if model.active != nil {
            await dismissSpace()
            model.active = nil
        }
        switch await openSpace(id: mode.rawValue) {
        case .opened:
            model.active = mode
            // Get out of the way: each space carries its own controls and an EXIT.
            dismissWindow(id: "console")
        default: model.active = nil
        }
    }
}
