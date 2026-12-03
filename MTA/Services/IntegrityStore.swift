import Foundation
import CryptoKit

struct IntegrityRecord: Codable, Hashable {
    let path: String
    let size: Int64
    let sha256: String
}

struct IntegrityDocument: Codable {
    var schema: Int = 1
    var createdAt: Date = Date()
    var runtimes: [String: [IntegrityRecord]] = [:]
}

struct IntegrityVerification {
    var matched = 0
    var missing = 0
    var changed = 0

    var summary: String {
        "一致 \(matched) · 缺失 \(missing) · 变更 \(changed)"
    }
}

enum IntegrityStore {
    static var fileURL: URL {
        let fm = FileManager.default
        let base = fm.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? fm.urls(for: .documentDirectory, in: .userDomainMask).first!
        let directory = base.appendingPathComponent("RuntimeSecurity", isDirectory: true)
        try? fm.createDirectory(at: directory, withIntermediateDirectories: true)
        return directory.appendingPathComponent("integrity-v1.json")
    }

    static func load() -> IntegrityDocument {
        guard let data = try? Data(contentsOf: fileURL),
              let document = try? JSONDecoder().decode(IntegrityDocument.self, from: data) else {
            return IntegrityDocument()
        }
        return document
    }

    @discardableResult
    static func register(_ entry: RuntimeEntry) throws -> [IntegrityRecord] {
        let records = fingerprint(entry)
        var document = load()
        document.runtimes[entry.id] = records
        document.createdAt = Date()
        try save(document)
        return records
    }

    static func storedRecords(for entry: RuntimeEntry) -> [IntegrityRecord] {
        load().runtimes[entry.id] ?? []
    }

    static func verify(_ entry: RuntimeEntry) -> IntegrityVerification {
        let stored = Dictionary(uniqueKeysWithValues: storedRecords(for: entry).map { ($0.path, $0) })
        var result = IntegrityVerification()
        let records = fingerprint(entry)

        for record in records {
            guard let old = stored[record.path] else { continue }
            if old.sha256 == record.sha256 { result.matched += 1 } else { result.changed += 1 }
        }
        let current = Set(records.map { $0.path })
        result.missing = stored.keys.filter { !current.contains($0) }.count
        return result
    }

    static func fingerprint(_ entry: RuntimeEntry) -> [IntegrityRecord] {
        let fm = FileManager.default
        let root = entry.url
        guard let enumerator = fm.enumerator(
            at: root,
            includingPropertiesForKeys: [.isRegularFileKey, .fileSizeKey],
            options: [.skipsHiddenFiles]
        ) else { return [] }

        var records: [IntegrityRecord] = []
        for case let fileURL as URL in enumerator {
            let values = try? fileURL.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey])
            guard values?.isRegularFile == true else { continue }
            let size = Int64(values?.fileSize ?? 0)
            guard let hash = sha256(of: fileURL) else { continue }
            let relative = fileURL.path.replacingOccurrences(of: root.path + "/", with: "")
            records.append(IntegrityRecord(path: relative, size: size, sha256: hash))
        }
        return records.sorted { $0.path < $1.path }
    }

    static func sha256(of url: URL) -> String? {
        guard let handle = try? FileHandle(forReadingFrom: url) else { return nil }
        defer { try? handle.close() }
        var hasher = SHA256()
        while true {
            let chunk = (try? handle.read(upToCount: 1 << 20)) ?? nil
            guard let data = chunk, !data.isEmpty else { break }
            hasher.update(data: data)
        }
        return hasher.finalize().map { String(format: "%02x", $0) }.joined()
    }

    private static func save(_ document: IntegrityDocument) throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        let data = try encoder.encode(document)
        try data.write(to: fileURL, options: .atomic)
    }
}
