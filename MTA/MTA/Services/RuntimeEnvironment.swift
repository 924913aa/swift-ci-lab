import Foundation

/// 把已安装运行时的 manifest.install.path_entries 组装成可执行的 PATH，
/// 并在界面上给出依赖缺口（对齐 ExtractedTools_README 的依赖关系）。
enum RuntimeEnvironment {
    static let pathCacheKey = "mta.runtime.path"
    static let envCacheKey = "mta.runtime.env"

    static let systemPaths = [
        "/var/jb/usr/bin",
        "/usr/bin",
        "/bin",
        "/usr/sbin",
        "/sbin"
    ]

    /// 文档里的硬依赖：这些工具没有 Theos 就无法编译/链接。
    static func hardRequirements(for directory: String) -> [String] {
        switch directory.lowercased() {
        case "buildtools", "build_tools", "ollvm":
            return ["Theos"]
        default:
            return []
        }
    }

    /// Theos 自身需要的文件，用于判断“文件就绪但不可用”。
    static let theosRequiredPaths = [
        "theos/sdks",
        "usr/bin/clang-16",
        "usr/bin/ld",
        "usr/bin/ldid"
    ]

    /// manifest 没写 path_entries 时的兜底：Python 的可执行文件在根目录，Theos 在 usr/bin。
    static func pathEntries(for entry: RuntimeEntry) -> [String] {
        if let declared = entry.manifest?.install?.pathEntries, !declared.isEmpty {
            return declared
        }
        switch entry.directoryName.lowercased() {
        case "python", "pythonruntime":
            return ["."]
        case "theos", "theosruntime":
            return ["usr/bin", "bin"]
        default:
            return ["bin"]
        }
    }

    static func environment(entries: [RuntimeEntry]) -> [String: String] {
        var values: [String: String] = [:]
        for entry in entries {
            guard let env = entry.manifest?.install?.environment else { continue }
            for (key, raw) in env {
                values[key] = raw.replacingOccurrences(of: "${RUNTIME_ROOT}", with: entry.url.path)
            }
        }
        return values
    }

    static func resolvedBinPaths(entries: [RuntimeEntry]) -> [String] {
        var paths: [String] = []
        let fm = FileManager.default
        for entry in entries {
            guard entry.state != .unknown else { continue }
            let list = pathEntries(for: entry)
            for item in list {
                let candidate = entry.url.appendingPathComponent(item).path
                var isDir: ObjCBool = false
                if fm.fileExists(atPath: candidate, isDirectory: &isDir), isDir.boolValue {
                    paths.append(candidate)
                }
            }
        }
        // 去重，保持顺序
        var seen = Set<String>()
        return paths.filter { seen.insert($0).inserted }
    }

    static func pathValue(entries: [RuntimeEntry]) -> String {
        (resolvedBinPaths(entries: entries) + systemPaths).joined(separator: ":")
    }

    static func currentPath() -> String {
        if let cached = UserDefaults.standard.string(forKey: pathCacheKey), !cached.isEmpty {
            return cached
        }
        let entries = RuntimeScanner().scan(roots: RuntimeScanner.defaultRoots())
        let value = pathValue(entries: entries)
        UserDefaults.standard.set(value, forKey: pathCacheKey)
        return value
    }

    static func refreshCache(entries: [RuntimeEntry]) {
        UserDefaults.standard.set(pathValue(entries: entries), forKey: pathCacheKey)
        UserDefaults.standard.set(environment(entries: entries), forKey: envCacheKey)
    }

    static func currentEnvironment() -> [String: String] {
        if let cached = UserDefaults.standard.dictionary(forKey: envCacheKey) as? [String: String] {
            var values = cached
            values["PATH"] = currentPath()
            return values
        }
        let entries = RuntimeScanner().scan(roots: RuntimeScanner.defaultRoots())
        var values = environment(entries: entries)
        values["PATH"] = pathValue(entries: entries)
        return values
    }

    /// 返回每个运行时的依赖提示；没有缺口返回空数组。
    static func dependencyNotes(for entry: RuntimeEntry, all: [RuntimeEntry]) -> [String] {
        var notes: [String] = []
        let installedNames = Set(all.filter { $0.state == .ready }.map { $0.displayName })
        for requirement in hardRequirements(for: entry.directoryName) where !installedNames.contains(requirement) {
            notes.append("依赖 \(requirement)，当前未安装")
        }
        if entry.directoryName.lowercased().contains("theos"), entry.state == .ready {
            let fm = FileManager.default
            let missing = theosRequiredPaths.filter { relative in
                !fm.fileExists(atPath: entry.url.appendingPathComponent(relative).path)
            }
            if !missing.isEmpty {
                notes.append("Theos 缺少：\(missing.joined(separator: "、"))")
            }
        }
        return notes
    }
}
