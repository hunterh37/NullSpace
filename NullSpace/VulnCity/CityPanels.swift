import SwiftUI

struct CityHUD: View {
    @Bindable var city: CityModel
    let host: String

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            Text("VULN CITY").font(.mono(20, .bold)).tracking(4)
            Text(city.report?.repo ?? "—").font(.mono(15, .semibold)).lineLimit(1)
            HStack(spacing: 22) {
                ForEach(Severity.allCases, id: \.self) { s in
                    VStack(alignment: .leading, spacing: 4) {
                        Text("\(city.count(s))").font(.mono(28, .light)).monospacedDigit()
                            .opacity(Double(s.white))
                        Text(s.rawValue.uppercased()).font(.mono(9, .semibold)).tracking(1.2).opacity(0.5)
                    }
                }
            }
            if let summary = city.report?.summary {
                Hairline()
                Text(summary).font(.mono(13)).lineSpacing(4).foregroundStyle(.white.opacity(0.8))
                    .fixedSize(horizontal: false, vertical: true)
            }
            Hairline()
            VStack(alignment: .leading, spacing: 8) {
                key("■", "white building · has findings, brighter = worse")
                key("□", "dark building · clean · height = lines of code")
                key("⌒", "arch · tainted data from source to sink")
            }
            Text("pinch a building to read its findings")
                .font(.mono(11)).foregroundStyle(.white.opacity(0.4))
            Hairline()
            HStack(spacing: 10) {
                TextField("owner/repo", text: $city.repoInput)
                    .font(.mono(14))
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .padding(.horizontal, 12).padding(.vertical, 9)
                    .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(.white.opacity(0.35), lineWidth: 1))
                    .onSubmit { Task { await city.scan(host: host) } }
                Button(city.scanning ? "…" : "SCAN") { Task { await city.scan(host: host) } }
                    .buttonStyle(MonoButton()).disabled(city.scanning)
            }
            Text(city.status).font(.mono(11)).foregroundStyle(.white.opacity(0.45)).lineLimit(2)
            HStack(spacing: 10) {
                MonoToggle(options: [(false, "TABLE"), (true, "STREET")], value: $city.streetLevel)
                Spacer()
                ExitButton()
            }
        }
        .padding(30)
        .frame(width: 420, alignment: .leading)
        .foregroundStyle(.white)
        .panel()
    }

    private func key(_ g: String, _ t: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Text(g).font(.mono(14)).frame(width: 18)
            Text(t).font(.mono(12)).foregroundStyle(.white.opacity(0.75))
        }
    }
}

struct CityInspector: View {
    let city: CityModel

    var body: some View {
        Group {
            if let file = city.selectedFile {
                let fs = city.findings(for: file.path)
                VStack(alignment: .leading, spacing: 16) {
                    HStack {
                        Caption(fs.isEmpty ? "Clean" : "\(fs.count) finding\(fs.count == 1 ? "" : "s")")
                        Spacer()
                        Button { city.selectedPath = nil } label: { Image(systemName: "xmark") }
                            .buttonStyle(.plain).font(.system(size: 16, weight: .light))
                    }
                    Text(file.name).font(.mono(22, .semibold)).lineLimit(1).minimumScaleFactor(0.6)
                    Text(file.path).font(.mono(12)).foregroundStyle(.white.opacity(0.5)).lineLimit(2)
                    Text("\(file.lines) lines\(file.lang.map { " · \($0)" } ?? "")").font(.mono(12)).foregroundStyle(.white.opacity(0.5))
                    Hairline()
                    if fs.isEmpty {
                        Text("No findings. This building stays dark.").font(.mono(14)).foregroundStyle(.white.opacity(0.7))
                    } else {
                        ScrollView {
                            VStack(alignment: .leading, spacing: 22) {
                                ForEach(fs) { f in finding(f) }
                            }
                        }
                        .frame(maxHeight: 460)
                    }
                }
                .padding(30)
                .frame(width: 460, alignment: .leading)
                .foregroundStyle(.white)
                .panel()
            } else {
                Color.clear.frame(width: 460, height: 10)
            }
        }
        .animation(.easeInOut(duration: 0.2), value: city.selectedPath)
    }

    private func finding(_ f: Finding) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(f.level.glyph).font(.mono(11))
                Text(f.severity.uppercased()).font(.mono(11, .bold)).tracking(1.5)
                Spacer()
                Text([f.cwe, f.line.map { "L\($0)" }].compactMap { $0 }.joined(separator: " · "))
                    .font(.mono(11)).foregroundStyle(.white.opacity(0.5))
            }
            .opacity(Double(max(0.55, f.level.white)))
            Text(f.title).font(.mono(15, .semibold))
            Text(f.detail).font(.mono(13)).lineSpacing(3).foregroundStyle(.white.opacity(0.8))
                .fixedSize(horizontal: false, vertical: true)
            if let fix = f.fix {
                HStack(alignment: .top, spacing: 8) {
                    Text("FIX").font(.mono(10, .bold)).tracking(1.5)
                        .padding(.horizontal, 6).padding(.vertical, 2)
                        .background(Color.white, in: RoundedRectangle(cornerRadius: 4)).foregroundStyle(.black)
                    Text(fix).font(.mono(12)).lineSpacing(3).foregroundStyle(.white.opacity(0.75))
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }
}

struct CityControls: View {
    @Bindable var city: CityModel
    let host: String

    var body: some View {
        VStack(alignment: .leading, spacing: 26) {
            HStack(spacing: 36) {
                Stat(value: "\(city.report?.files.count ?? 0)", label: "FILES")
                ForEach(Severity.allCases, id: \.self) { s in
                    Stat(value: "\(city.count(s))", label: s.rawValue.uppercased())
                }
            }
            VStack(alignment: .leading, spacing: 10) {
                Caption("GitHub repository")
                HStack(spacing: 12) {
                    TextField("owner/repo", text: $city.repoInput)
                        .font(.mono(16))
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .padding(.horizontal, 14).padding(.vertical, 11)
                        .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(.white.opacity(0.35), lineWidth: 1))
                        .frame(maxWidth: 380)
                        .onSubmit { Task { await city.scan(host: host) } }
                    Button(city.scanning ? "SCANNING…" : "SCAN") { Task { await city.scan(host: host) } }
                        .buttonStyle(MonoButton(filled: true))
                        .disabled(city.scanning)
                    Button("DEMO") { city.loadDemo() }.buttonStyle(MonoButton())
                }
                Text(city.status).font(.mono(12)).foregroundStyle(.white.opacity(0.5)).lineLimit(2)
            }
            VStack(alignment: .leading, spacing: 10) {
                Caption("Scale")
                MonoToggle(options: [(false, "TABLE"), (true, "STREET")], value: $city.streetLevel)
                    .frame(width: 300)
            }
            Text("Each file is a building. Height is lines of code. Claude reads the riskiest files and lights up the vulnerable ones; arches trace untrusted input to the code that trusts it.")
                .font(.mono(13)).lineSpacing(4).foregroundStyle(.white.opacity(0.6))
                .frame(maxWidth: 620, alignment: .leading)
        }
    }
}
