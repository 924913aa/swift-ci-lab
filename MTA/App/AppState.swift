import Foundation
import SwiftUI

@MainActor
final class AppState: ObservableObject {
    @Published var entries: [RuntimeEntry] = []
    @Published var isScanning = false
    @Published var lastScan: Date?
    @Published var probeResults: [String: ProbeResult] = [:]
    @Published var integritySummaries: [String: String] = [:]
    @Published var banner: String?
    @Published var installPhases: [String: ToolInstallPhase] = [:]
    @Published var installProgress: [String: Double] = [:]
    @Published var installNotes: [String: String] = [:]

    let roots: [URL] = RuntimeScanner.defaultRoots()

    var readyCount: Int { entries.filter { $0.state == .ready }.count }
    var issueCount: Int { entries.filter { $0.state != .ready }.count }
    var totalBytes: Int64 { entries.reduce(0) { $0 + $1.totalBytes } }
    var totalSizeText: String { ByteCountFormatter.string(fromByteCount: totalBytes, countStyle: .file) }

    func rescan() async {
        isScanning = true
        let roots = self.roots
        let scanned = await Task.detached(priority: .userInitiated) {
            RuntimeScanner().scan(roots: roots)
        }.value
        entries = scanned
        RuntimeEnvironment.refreshCache(entries: scanned)
        lastScan = Date()
        isScanning = false
    }

    func install(_ package: ToolPackage) async {
        if installPhases[package.id]?.isBusy == true { return }
        installPhases[package.id] = .downloading
        installProgress[package.id] = 0
        installNotes[package.id] = "准备下载"
        do {
            try await ToolInstaller.install(package) { value, note in
                Task { @MainActor in
                    self.installProgress[package.id] = value
                    self.installNotes[package.id] = note
                }
            }
            installPhases[package.id] = .done
            installProgress[package.id] = 1
            installNotes[package.id] = "安装完成，已注入 PATH"
            await rescan()
        } catch {
            installPhases[package.id] = .failed(error.localizedDescription)
            installNotes[package.id] = error.localizedDescription
            banner = "安装失败：\(error.localizedDescription)"
        }
    }

    func probe(_ entry: RuntimeEntry) async {
        guard let spec = entry.manifest?.install?.probe, spec.executable != nil else {
            probeResults[entry.id] = ProbeResult(output: "manifest 未声明探活命令", matched: false, exitCode: -1)
            return
        }
        let runtimeRoot = entry.url
        let environment = entry.manifest?.install?.environment ?? [:]
        let result = await Task.detached(priority: .userInitiated) {
            ProbeRunner.probe(runtimeRoot: runtimeRoot, spec: spec, environment: environment)
        }.value
        probeResults[entry.id] = result
    }

    func registerIntegrity(_ entry: RuntimeEntry) async {
        let entry = entry
        let result = await Task.detached(priority: .userInitiated) { () -> Result<Int, Error> in
            do {
                let records = try IntegrityStore.register(entry)
                return .success(records.count)
            } catch {
                return .failure(error)
            }
        }.value

        switch result {
        case .success(let count):
            integritySummaries[entry.id] = "已登记 \(count) 个文件指纹"
        case .failure(let error):
            banner = "指纹登记失败：\(error.localizedDescription)"
        }
    }

    func verifyIntegrity(_ entry: RuntimeEntry) async {
        let entry = entry
        let hasRecords = !IntegrityStore.storedRecords(for: entry).isEmpty
        guard hasRecords else {
            integritySummaries[entry.id] = "尚未登记，请先登记指纹"
            return
        }
        let verification = await Task.detached(priority: .userInitiated) {
            IntegrityStore.verify(entry)
        }.value
        integritySummaries[entry.id] = verification.summary
    }
}
