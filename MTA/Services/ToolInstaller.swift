import Foundation
import Darwin
import ZIPFoundation

// MARK: - 可下载工具包

struct ToolPackage: Identifiable, Hashable {
    let id: String
    let title: String
    let subtitle: String
    let tools: [String]
    let parts: [URL]
    let partBytes: [Int64]
    let zipSHA256: String
    let requirements: [String]
    let installOrder: Int

    var downloadBytes: Int64 { partBytes.reduce(0, +) }
    var sizeText: String { ByteCountFormatter.string(fromByteCount: downloadBytes, countStyle: .file) }
    var fileName: String { "\(id).zip" }
}

enum ToolPackages {
    private static let rawBase = "https://raw.githubusercontent.com/924913aa/swift-ci-lab/main/tools"

    /// 基础包：Python / Node / CoreTools / BuildTools / ReverseTools / OLLVM / Codex CLI
    static let base = ToolPackage(
        id: "base",
        title: "基础开发工具",
        subtitle: "7 个工具 · 解压后约 1.6 GB",
        tools: ["Python", "Node", "CoreTools", "BuildTools", "ReverseTools", "OLLVM", "codex-cli"],
        parts: (0...3).compactMap { URL(string: "\(rawBase)/p2.zip.0\($0)") },
        partBytes: [83_886_080, 83_886_080, 83_886_080, 34_041_792],
        zipSHA256: "5063de321a9e74f3e57020bf1b6f777cdb20f29c87e09b237492012dbbff0ac7",
        requirements: ["BuildTools、OLLVM 需要先装 Theos 才能编译", "Python、Node、CoreTools 可独立使用"],
        installOrder: 1
    )

    /// Theos 包：clang-16 / ld / ldid / iPhoneOS SDK / headers
    static let theos = ToolPackage(
        id: "theos",
        title: "Theos 编译环境",
        subtitle: "clang-16 + ld + ldid + iPhoneOS SDK",
        tools: ["TheosRuntime"],
        parts: (0...3).compactMap { URL(string: "\(rawBase)/p1.zip.0\($0)") },
        partBytes: [83_886_080, 83_886_080, 83_886_080, 82_916_483],
        zipSHA256: "55fdf788e8687a297143d355203691ba978b98efe817c3898d58afcef9e5df9b",
        requirements: ["装完即可用 clang-16 / ld / ldid / iPhoneOS16.5 SDK", "BuildTools、OLLVM 依赖本包"],
        installOrder: 0
    )

    static let packages: [ToolPackage] = [theos, base]

    static func package(for tool: String) -> ToolPackage? {
        packages.first { $0.tools.contains(tool) }
    }

    static let toolDependencies: [String: [String]] = [
        "BuildTools": ["TheosRuntime"],
        "OLLVM": ["TheosRuntime"]
    ]

    static let toolSummary: [String: String] = [
        "Python": "python3 / pip3，根目录可执行",
        "Node": "NodeMobile.framework + node",
        "CoreTools": "coreutils、shell 基础命令",
        "BuildTools": "cmake 3.27.9 / ninja 1.11.1",
        "ReverseTools": "radare2 / rasm2 / mt-rev",
        "OLLVM": "混淆版 clang / clang++",
        "TheosRuntime": "Theos + SDK + 工具链",
        "codex-cli": "Codex CLI 可执行文件"
    ]
}

// MARK: - 安装状态

enum ToolInstallPhase: Equatable {
    case idle
    case downloading
    case verifying
    case extracting
    case signing
    case done
    case failed(String)

    var label: String {
        switch self {
        case .idle: return "未安装"
        case .downloading: return "下载中"
        case .verifying: return "校验中"
        case .extracting: return "解压中"
        case .signing: return "签名中"
        case .done: return "已安装"
        case .failed: return "失败"
        }
    }

    var isBusy: Bool {
        switch self {
        case .downloading, .verifying, .extracting, .signing: return true
        default: return false
        }
    }
}

// MARK: - 安装器

enum ToolInstallError: LocalizedError {
    case checksumMismatch
    case unzipFailed(String)
    case missingPayload

    var errorDescription: String? {
        switch self {
        case .checksumMismatch: return "安装包 SHA256 校验失败，已丢弃"
        case .unzipFailed(let message): return "解压失败：\(message)"
        case .missingPayload: return "安装包里没有 ExtractedTools 目录"
        }
    }
}

struct ToolInstaller {
    static var documents: URL {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
    }

    static var toolsRoot: URL {
        documents.appendingPathComponent("ExtractedTools", isDirectory: true)
    }

    static var downloadsRoot: URL {
        documents.appendingPathComponent("Downloads", isDirectory: true)
    }

    static func isInstalled(_ tool: String) -> Bool {
        let fm = FileManager.default
        let path = toolsRoot.appendingPathComponent(tool).path
        return fm.fileExists(atPath: path)
    }

    /// 下载 → 合并分卷 → 校验 → 解压 → 修正权限 → 签名。
    static func install(
        _ package: ToolPackage,
        progress: @escaping @Sendable (Double, String) -> Void
    ) async throws {
        let fm = FileManager.default
        try fm.createDirectory(at: toolsRoot, withIntermediateDirectories: true)
        try fm.createDirectory(at: downloadsRoot, withIntermediateDirectories: true)

        let work = downloadsRoot.appendingPathComponent(package.id, isDirectory: true)
        try fm.createDirectory(at: work, withIntermediateDirectories: true)

        // 1. 分卷下载（支持断点续传）
        let total = Double(max(package.downloadBytes, 1))
        var completed: Int64 = 0
        for (index, remote) in package.parts.enumerated() {
            let expected = package.partBytes[index]
            let destination = work.appendingPathComponent(String(format: "part%02d", index))
            if let attrs = try? fm.attributesOfItem(atPath: destination.path),
               let size = attrs[.size] as? Int64, size == expected {
                completed += expected
                progress(Double(completed) / total, "第 \(index + 1)/\(package.parts.count) 卷已存在")
                continue
            }
            progress(Double(completed) / total, "下载第 \(index + 1)/\(package.parts.count) 卷")
            try await fetchPart(remote, to: destination)
            completed += expected
            progress(min(0.95, Double(completed) / total), "第 \(index + 1)/\(package.parts.count) 卷完成")
        }

        // 2. 合并
        let archive = work.appendingPathComponent(package.fileName)
        try? fm.removeItem(at: archive)
        fm.createFile(atPath: archive.path, contents: nil)
        let writeHandle = try FileHandle(forWritingTo: archive)
        defer { try? writeHandle.close() }
        for index in package.parts.indices {
            let part = work.appendingPathComponent(String(format: "part%02d", index))
            let readHandle = try FileHandle(forReadingFrom: part)
            while let chunk = try readHandle.read(upToCount: 4 << 20), !chunk.isEmpty {
                try writeHandle.write(contentsOf: chunk)
            }
            try? readHandle.close()
        }

        // 3. 校验
        progress(0.96, "校验 SHA256")
        guard let digest = IntegrityStore.sha256(of: archive), digest.lowercased() == package.zipSHA256.lowercased() else {
            try? fm.removeItem(at: archive)
            throw ToolInstallError.checksumMismatch
        }

        // 4. 解压
        progress(0.97, "解压安装包")
        let extractRoot = work.appendingPathComponent("extract", isDirectory: true)
        try? fm.removeItem(at: extractRoot)
        try fm.createDirectory(at: extractRoot, withIntermediateDirectories: true)
        do {
            try fm.unzipItem(at: archive, to: extractRoot)
        } catch {
            throw ToolInstallError.unzipFailed(error.localizedDescription)
        }

        let payload = extractRoot.appendingPathComponent("ExtractedTools", isDirectory: true)
        guard fm.fileExists(atPath: payload.path) else { throw ToolInstallError.missingPayload }

        // 5. 落盘
        let children = try fm.contentsOfDirectory(at: payload, includingPropertiesForKeys: nil)
        for child in children {
            let target = toolsRoot.appendingPathComponent(child.lastPathComponent)
            if package.id == "theos" || package.tools.contains(child.lastPathComponent) {
                try? fm.removeItem(at: target)
                try fm.moveItem(at: child, to: target)
            }
        }

        // 6. 权限 + 签名
        progress(0.98, "修复执行权限")
        preparePermissions(root: toolsRoot, package: package)
        progress(0.99, "ldid 重签名")
        signExecutables(root: toolsRoot, package: package)

        // 7. 清理安装包，释放空间
        try? fm.removeItem(at: work)
        RuntimeEnvironment.refreshCache(entries: RuntimeScanner().scan(roots: RuntimeScanner.defaultRoots()))
        progress(1, "安装完成")
    }

    private static func fetchPart(_ remote: URL, to destination: URL) async throws {
        var candidates = [remote]
        for prefix in RuntimeDownloader().proxyPrefixes {
            if let proxied = URL(string: prefix + remote.absoluteString) { candidates.append(proxied) }
        }
        var lastError: Error = DownloadError.noData
        for candidate in candidates {
            do {
                var request = URLRequest(url: candidate)
                request.timeoutInterval = 600
                let (data, response) = try await URLSession.shared.data(for: request)
                guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
                    throw DownloadError.badStatus((response as? HTTPURLResponse)?.statusCode ?? -1)
                }
                guard !data.isEmpty else { throw DownloadError.noData }
                try? FileManager.default.removeItem(at: destination)
                try data.write(to: destination, options: .atomic)
                return
            } catch {
                lastError = error
            }
        }
        throw lastError
    }

    private static func preparePermissions(root: URL, package: ToolPackage) {
        let fm = FileManager.default
        guard let enumerator = fm.enumerator(at: root, includingPropertiesForKeys: [.isDirectoryKey, .isRegularFileKey]) else { return }
        for case let url as URL in enumerator {
            let values = try? url.resourceValues(forKeys: [.isDirectoryKey, .isRegularFileKey])
            if values?.isDirectory == true {
                chmod(url.path, 0o755)
            } else if values?.isRegularFile == true {
                if isMachO(url) { chmod(url.path, 0o755) } else { chmod(url.path, 0o644) }
            }
        }
    }

    private static func signExecutables(root: URL, package: ToolPackage) {
        guard let ldid = Bundle.main.url(forResource: "ldid", withExtension: "bin") else { return }
        let fm = FileManager.default
        try? fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: ldid.path)
        guard let enumerator = fm.enumerator(at: root, includingPropertiesForKeys: [.isRegularFileKey]) else { return }
        for case let url as URL in enumerator {
            guard isMachO(url) else { continue }
            let relative = url.path.replacingOccurrences(of: root.path + "/", with: "")
            let top = relative.split(separator: "/").first.map(String.init) ?? ""
            guard package.tools.contains(top) || package.id == "theos" else { continue }

            // 只给入口可执行文件补签；框架内的 dylib 保留原签名。
            let parent = url.deletingLastPathComponent().lastPathComponent
            let isToolBinary = parent == "bin" || parent == "usr" || parent == "libexec"
                || url.deletingLastPathComponent() == root.appendingPathComponent(top)
                || url.deletingLastPathComponent() == root
            guard isToolBinary else { continue }
            _ = ProcessRunner.run(executable: ldid.path, arguments: ["-S", url.path])
        }
    }

    private static func isMachO(_ url: URL) -> Bool {
        guard let handle = try? FileHandle(forReadingFrom: url) else { return false }
        defer { try? handle.close() }
        guard let head = try? handle.read(upToCount: 4), head.count == 4 else { return false }
        let magic = head.withUnsafeBytes { $0.load(as: UInt32.self) }
        return magic == 0xfeedfacf || magic == 0xcffaedfe || magic == 0xcafebabe || magic == 0xbebafeca
    }
}
