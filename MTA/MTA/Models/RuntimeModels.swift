import Foundation

// MARK: - manifest.json 契约

struct RuntimeManifest: Codable, Hashable {
    var components: [String: String]?
    var format: Int?
    var minimumIOS: String?
    var install: InstallBlock?

    enum CodingKeys: String, CodingKey {
        case components, format, install
        case minimumIOS = "minimum_ios"
    }
}

struct InstallBlock: Codable, Hashable {
    var pathEntries: [String]?
    var environment: [String: String]?
    var probe: ProbeSpec?
    var requiredPaths: [String]?
    var signPaths: [String]?

    enum CodingKeys: String, CodingKey {
        case environment, probe
        case pathEntries = "path_entries"
        case requiredPaths = "required_paths"
        case signPaths = "sign_paths"
    }
}

struct ProbeSpec: Codable, Hashable {
    var executable: String?
    var arguments: [String]?
    var contains: String?
}

// MARK: - 运行时状态

enum RuntimeState: String, Codable, CaseIterable {
    case ready
    case broken
    case unknown

    var label: String {
        switch self {
        case .ready: return "就绪"
        case .broken: return "不完整"
        case .unknown: return "未知"
        }
    }
}

// MARK: - 扫描结果

struct RuntimeEntry: Identifiable, Hashable {
    let directoryName: String
    let displayName: String
    let root: URL
    let manifest: RuntimeManifest?
    let fileCount: Int
    let totalBytes: Int64
    let state: RuntimeState
    let note: String?

    var id: String { directoryName }

    var url: URL {
        root.appendingPathComponent(directoryName, isDirectory: true)
    }

    var versionText: String {
        guard let components = manifest?.components, !components.isEmpty else { return "无组件声明" }
        return components
            .sorted { $0.key.localizedStandardCompare($1.key) == .orderedAscending }
            .map { "\($0.key) \($0.value)" }
            .joined(separator: " · ")
    }

    var sizeText: String {
        ByteCountFormatter.string(fromByteCount: totalBytes, countStyle: .file)
    }

    var manifestPath: URL { url.appendingPathComponent("manifest.json") }
}

// MARK: - 已知运行时元数据

enum RuntimeCatalog {
    static func displayName(for directory: String) -> String {
        switch directory.lowercased() {
        case "codex-cli", "codex_cli": return "Codex CLI"
        case "core_tools", "coretools": return "CoreTools"
        case "build_tools", "buildtools": return "BuildTools"
        case "node": return "Node.js"
        case "ollvm": return "OLLVM"
        case "theos", "theosruntime": return "Theos"
        case "python", "pythonruntime": return "Python"
        case "reversetools", "reverse_tools": return "ReverseTools"
        default: return directory
        }
    }

    static func symbolName(for directory: String) -> String {
        switch directory.lowercased() {
        case "codex-cli", "codex_cli": return "terminal.fill"
        case "core_tools", "coretools": return "wrench.and.screwdriver.fill"
        case "build_tools", "buildtools": return "hammer.fill"
        case "node": return "chevron.left.forwardslash.chevron.right"
        case "ollvm": return "eye.slash.fill"
        case "theos", "theosruntime": return "shippingbox.fill"
        case "python", "pythonruntime": return "p.circle.fill"
        case "reversetools", "reverse_tools": return "binoculars.fill"
        default: return "square.stack.3d.up.fill"
        }
    }
}
