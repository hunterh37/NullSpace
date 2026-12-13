import Foundation
import Observation

struct CityReport: Codable {
    var repo: String
    var files: [CityFile]
    var findings: [Finding]
    var flows: [CityFlow] = []
    var summary: String?
    var engine: String?
}

struct CityFile: Codable, Identifiable, Hashable {
    var path: String
    var lines: Int
    var lang: String?
    var id: String { path }
    /// Top-level folder, or two levels deep when that's where the structure is (src/auth, vulnerabilities/sqli).
    var district: String {
        let parts = path.split(separator: "/")
        if parts.count > 2 { return parts[0...1].joined(separator: "/") }
        return parts.count == 2 ? String(parts[0]) : "/"
    }
    var name: String { String(path.split(separator: "/").last ?? Substring(path)) }
}

struct Finding: Codable, Identifiable, Hashable {
    var id: String
    var file: String
    var line: Int?
    var severity: String
    var title: String
    var detail: String
    var fix: String?
    var cwe: String?
    var level: Severity { Severity(severity) }
}

/// Tainted data travelling from where it enters (`from`) to where it does damage (`to`).
struct CityFlow: Codable, Hashable {
    var from: String
    var to: String
    var label: String
}

@Observable
@MainActor
final class CityModel {
    var report: CityReport?
    var repoInput = "digininja/DVWA"
    var status = "demo report loaded"
    var scanning = false
    var selectedPath: String?
    var streetLevel = false
    private(set) var revision = 0

    init() { loadDemo() }

    var findingsByFile: [String: [Finding]] {
        Dictionary(grouping: report?.findings ?? [], by: \.file)
    }

    func findings(for path: String) -> [Finding] {
        (findingsByFile[path] ?? []).sorted { $0.level.white > $1.level.white }
    }

    func count(_ s: Severity) -> Int { report?.findings.filter { $0.level == s }.count ?? 0 }

    var selectedFile: CityFile? { report?.files.first { $0.path == selectedPath } }

    func loadDemo() {
        guard let url = Bundle.main.url(forResource: "demo_city", withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let r = try? JSONDecoder().decode(CityReport.self, from: data) else {
            status = "no demo report bundled"; return
        }
        apply(r)
        status = "demo · \(r.repo) · \(r.engine ?? "cached")"
    }

    func scan(host: String) async {
        let repo = repoInput.trimmingCharacters(in: .whitespaces)
        guard !repo.isEmpty,
              var comps = URLComponents(string: "http://\(host)/city") else { return }
        comps.queryItems = [URLQueryItem(name: "repo", value: repo)]
        guard let url = comps.url else { return }
        scanning = true
        status = "cloning and scanning \(repo)… (Claude reads the riskiest files)"
        defer { scanning = false }
        do {
            var req = URLRequest(url: url)
            req.timeoutInterval = 300
            let (data, resp) = try await URLSession.shared.data(for: req)
            guard (resp as? HTTPURLResponse)?.statusCode == 200 else {
                status = "scan failed: \(String(data: data, encoding: .utf8)?.prefix(120) ?? "error")"; return
            }
            let r = try JSONDecoder().decode(CityReport.self, from: data)
            apply(r)
            status = "\(r.repo) · \(r.files.count) files · \(r.findings.count) findings · \(r.engine ?? "")"
        } catch {
            status = "scan failed: \(error.localizedDescription)"
        }
    }

    private func apply(_ r: CityReport) {
        report = r
        selectedPath = nil
        revision += 1
    }
}
