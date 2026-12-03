import Foundation

enum DownloadError: LocalizedError {
    case invalidURL
    case badStatus(Int)
    case noData

    var errorDescription: String? {
        switch self {
        case .invalidURL: return "下载地址无效"
        case .badStatus(let code): return "HTTP \(code)"
        case .noData: return "响应为空"
        }
    }
}

struct RuntimeDownloader {
    /// 原版 runtime-manifest.json 里的 GitHub 代理前缀
    var proxyPrefixes: [String] = ["https://gh-proxy.org/", "https://ghproxy.net/"]

    func download(
        remote: URL,
        to destination: URL,
        progress: @escaping (Double) -> Void
    ) async throws -> URL {
        try FileManager.default.createDirectory(
            at: destination.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )

        var lastError: Error = DownloadError.noData
        for candidate in candidates(for: remote) {
            do {
                return try await fetch(candidate, to: destination, progress: progress)
            } catch {
                lastError = error
                try? FileManager.default.removeItem(at: destination)
            }
        }
        throw lastError
    }

    private func candidates(for url: URL) -> [URL] {
        var list = [url]
        for prefix in proxyPrefixes {
            if let proxied = URL(string: prefix + url.absoluteString) { list.append(proxied) }
        }
        return list
    }

    private func fetch(_ url: URL, to destination: URL, progress: @escaping (Double) -> Void) async throws -> URL {
        var request = URLRequest(url: url)
        request.timeoutInterval = 60

        var existing: Int64 = 0
        if let attributes = try? FileManager.default.attributesOfItem(atPath: destination.path),
           let size = attributes[.size] as? Int64, size > 0 {
            existing = size
            request.setValue("bytes=\(existing)-", forHTTPHeaderField: "Range")
        }

        let (bytes, response) = try await URLSession.shared.bytes(for: request)
        guard let http = response as? HTTPURLResponse else { throw DownloadError.noData }
        guard (200...299).contains(http.statusCode) else { throw DownloadError.badStatus(http.statusCode) }

        if http.statusCode == 200 {
            existing = 0
            try? FileManager.default.removeItem(at: destination)
        }

        let expected = Int64(http.value(forHTTPHeaderField: "Content-Length") ?? "0") ?? 0

        FileManager.default.createFile(atPath: destination.path, contents: nil)
        let handle = try FileHandle(forWritingTo: destination)
        defer { try? handle.close() }
        if existing > 0 { try handle.seek(toOffset: UInt64(existing)) }

        var buffer = Data()
        buffer.reserveCapacity(1 << 16)
        var received: Int64 = 0

        for try await byte in bytes {
            buffer.append(byte)
            if buffer.count >= (1 << 16) {
                try handle.write(contentsOf: buffer)
                received += Int64(buffer.count)
                buffer.removeAll(keepingCapacity: true)
                if expected > 0 {
                    progress(min(1, Double(existing + received) / Double(existing + expected)))
                }
            }
        }
        if !buffer.isEmpty {
            try handle.write(contentsOf: buffer)
            received += Int64(buffer.count)
        }
        progress(1)
        return destination
    }
}

enum RuntimeVerifier {
    static func matches(_ file: URL, expectedSHA256: String) -> Bool {
        guard let actual = IntegrityStore.sha256(of: file) else { return false }
        return actual.lowercased() == expectedSHA256.lowercased()
    }
}

struct LdidSigner {
    /// 对 install.sign_paths 逐个重签，需要设备上有 ldid（TheosRuntime/usr/bin/ldid）。
    static func sign(binary: URL, entitlements: URL?, ldid: URL) throws {
        var arguments: [String] = []
        if let entitlements {
            arguments = ["-S\(entitlements.path)", binary.path]
        } else {
            arguments = ["-S", binary.path]
        }
        let result = ProcessRunner.run(executable: ldid.path, arguments: arguments)
        guard result.exitCode == 0 else {
            throw NSError(
                domain: "LdidSigner",
                code: Int(result.exitCode),
                userInfo: [NSLocalizedDescriptionKey: result.combined]
            )
        }
    }
}
