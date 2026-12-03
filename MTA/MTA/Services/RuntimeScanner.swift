import Foundation

enum ManifestLoader {
    static let decoder = JSONDecoder()

    static func load(from url: URL) -> RuntimeManifest? {
        guard let data = try? Data(contentsOf: url) else { return nil }
        return try? decoder.decode(RuntimeManifest.self, from: data)
    }

    static func rawText(from url: URL) -> String? {
        guard let data = try? Data(contentsOf: url) else { return nil }
        guard let object = try? JSONSerialization.jsonObject(with: data),
              let pretty = try? JSONSerialization.data(withJSONObject: object, options: [.prettyPrinted, .sortedKeys]) else {
            return String(data: data, encoding: .utf8)
        }
        return String(data: pretty, encoding: .utf8)
    }
}

struct RuntimeScanner {
    static func defaultRoots() -> [URL] {
        var roots: [URL] = []
        let fm = FileManager.default
        if let documents = fm.urls(for: .documentDirectory, in: .userDomainMask).first {
            roots.append(documents.appendingPathComponent("ExtractedTools", isDirectory: true))
        }
        if let bundled = Bundle.main.url(forResource: "ManagedRuntimes", withExtension: nil) {
            roots.append(bundled)
        }
        return roots
    }

    func scan(roots: [URL]) -> [RuntimeEntry] {
        let fm = FileManager.default
        var results: [RuntimeEntry] = []

        for root in roots {
            guard let children = try? fm.contentsOfDirectory(
                at: root,
                includingPropertiesForKeys: [.isDirectoryKey],
                options: [.skipsHiddenFiles]
            ) else { continue }

            for child in children {
                let isDirectory = (try? child.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) ?? false
                guard isDirectory else { continue }
                results.append(makeEntry(directory: child.lastPathComponent, root: root))
            }
        }

        return results.sorted { lhs, rhs in
            lhs.displayName.localizedStandardCompare(rhs.displayName) == .orderedAscending
        }
    }

    private func makeEntry(directory: String, root: URL) -> RuntimeEntry {
        let url = root.appendingPathComponent(directory, isDirectory: true)
        let manifest = ManifestLoader.load(from: url.appendingPathComponent("manifest.json"))
        let stats = directoryStats(url)

        var state: RuntimeState = .ready
        var note: String?

        if stats.files == 0 {
            state = .broken
            note = "目录为空"
        } else if manifest == nil {
            state = .unknown
            note = "manifest.json 缺失或解析失败"
        }

        return RuntimeEntry(
            directoryName: directory,
            displayName: RuntimeCatalog.displayName(for: directory),
            root: root,
            manifest: manifest,
            fileCount: stats.files,
            totalBytes: stats.bytes,
            state: state,
            note: note
        )
    }

    private func directoryStats(_ url: URL) -> (files: Int, bytes: Int64) {
        var files = 0
        var bytes: Int64 = 0
        guard let enumerator = FileManager.default.enumerator(
            at: url,
            includingPropertiesForKeys: [.isRegularFileKey, .fileSizeKey, .isSymbolicLinkKey],
            options: [.skipsHiddenFiles]
        ) else { return (0, 0) }

        for case let fileURL as URL in enumerator {
            let values = try? fileURL.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey, .isSymbolicLinkKey])
            guard values?.isRegularFile == true, values?.isSymbolicLink != true else { continue }
            files += 1
            bytes += Int64(values?.fileSize ?? 0)
        }
        return (files, bytes)
    }
}
