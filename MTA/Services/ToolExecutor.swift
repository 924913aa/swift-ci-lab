import Foundation

struct ToolOutcome {
    let text: String
    let denied: Bool
}

enum ToolCatalog {
    static var definitions: [[String: Any]] {
        [
            tool(
                name: "execute_command",
                description: "在设备上执行一条 shell 命令，返回 stdout 和 stderr。需要 TrollStore 权限，否则会失败。",
                properties: [
                    "cmd": ["type": "string", "description": "要执行的命令"],
                    "workdir": ["type": "string", "description": "工作目录，可省略"]
                ],
                required: ["cmd"]
            ),
            tool(
                name: "read_file",
                description: "读取文本文件内容，返回前 200KB。",
                properties: ["path": ["type": "string", "description": "文件的绝对路径"]],
                required: ["path"]
            ),
            tool(
                name: "write_file",
                description: "写入或覆盖文本文件，自动创建父目录。",
                properties: [
                    "path": ["type": "string", "description": "文件绝对路径"],
                    "content": ["type": "string", "description": "完整文件内容"]
                ],
                required: ["path", "content"]
            ),
            tool(
                name: "list_directory",
                description: "列出目录下的文件与子目录。",
                properties: ["path": ["type": "string", "description": "目录绝对路径"]],
                required: ["path"]
            ),
            tool(
                name: "search_files",
                description: "在指定根目录下按文件名（子串）搜索，最多返回 50 条。",
                properties: [
                    "pattern": ["type": "string", "description": "文件名匹配片段"],
                    "root": ["type": "string", "description": "搜索根目录"]
                ],
                required: ["pattern", "root"]
            )
        ]
    }

    private static func tool(
        name: String,
        description: String,
        properties: [String: [String: String]],
        required: [String]
    ) -> [String: Any] {
        [
            "type": "function",
            "function": [
                "name": name,
                "description": description,
                "parameters": [
                    "type": "object",
                    "properties": properties,
                    "required": required
                ]
            ]
        ]
    }
}

enum ToolExecutor {
    static let outputLimit = 6000

    static func run(_ call: ToolCall, permission: SessionPermission) -> ToolOutcome {
        guard let arguments = parse(call.arguments) else {
            return ToolOutcome(text: "参数不是合法 JSON：\(call.arguments.prefix(200))", denied: false)
        }

        if call.name == "execute_command",
           let command = arguments["cmd"] as? String,
           !permission.allows(command: command) {
            return ToolOutcome(
                text: "命令被权限拦截：\(command)\n当前模式：\(permission.mode.title)\n可在会话顶部开启「全权限」后重试。",
                denied: true
            )
        }

        let text: String
        switch call.name {
        case "execute_command":
            text = executeCommand(arguments, mode: permission.mode)
        case "read_file":
            text = readFile(arguments, mode: permission.mode)
        case "write_file":
            text = writeFile(arguments, mode: permission.mode)
        case "list_directory":
            text = listDirectory(arguments, mode: permission.mode)
        case "search_files":
            text = searchFiles(arguments, mode: permission.mode)
        default:
            text = "未知工具：\(call.name)"
        }
        return ToolOutcome(text: text, denied: false)
    }

    // MARK: - 工具实现

    private static func executeCommand(_ arguments: [String: Any], mode: SessionPermissionMode) -> String {
        guard let cmd = arguments["cmd"] as? String, !cmd.isEmpty else { return "缺少 cmd 参数" }
        var script = cmd
        if let workdir = arguments["workdir"] as? String, !workdir.isEmpty {
            guard isAllowed(workdir, mode: mode) else { return "工作目录不在允许范围内：\(workdir)" }
            script = "cd \(shellQuote(workdir)) && \(cmd)"
        }
        let output = ProcessRunner.run(
            executable: "/bin/sh",
            arguments: ["-c", script],
            environment: ["PATH": "/usr/bin:/bin:/usr/sbin:/sbin"]
        )
        var text = output.combined
        if output.exitCode != 0 { text = "exit \(output.exitCode)\n" + text }
        if text.isEmpty { text = "(无输出)" }
        return truncate(text)
    }

    private static func readFile(_ arguments: [String: Any], mode: SessionPermissionMode) -> String {
        guard let path = arguments["path"] as? String else { return "缺少 path 参数" }
        guard isAllowed(path, mode: mode) else { return "路径不在允许范围内：\(path)" }
        guard let data = try? Data(contentsOf: URL(fileURLWithPath: path)) else {
            return "读取失败或文件不存在：\(path)"
        }
        let capped = data.prefix(200 * 1024)
        guard let text = String(data: capped, encoding: .utf8) else {
            return "二进制文件，已读取 \(data.count) 字节，未转文本"
        }
        return truncate(text)
    }

    private static func writeFile(_ arguments: [String: Any], mode: SessionPermissionMode) -> String {
        guard let path = arguments["path"] as? String,
              let content = arguments["content"] as? String else { return "缺少 path 或 content 参数" }
        guard isAllowed(path, mode: mode) else { return "路径不在允许范围内：\(path)" }
        let url = URL(fileURLWithPath: path)
        do {
            try FileManager.default.createDirectory(
                at: url.deletingLastPathComponent(),
                withIntermediateDirectories: true
            )
            try content.write(to: url, atomically: true, encoding: .utf8)
            return "已写入 \(path)（\(content.count) 字符）"
        } catch {
            return "写入失败：\(error.localizedDescription)"
        }
    }

    private static func listDirectory(_ arguments: [String: Any], mode: SessionPermissionMode) -> String {
        guard let path = arguments["path"] as? String else { return "缺少 path 参数" }
        guard isAllowed(path, mode: mode) else { return "路径不在允许范围内：\(path)" }
        let fm = FileManager.default
        guard let items = try? fm.contentsOfDirectory(atPath: path) else {
            return "目录不存在或不可读：\(path)"
        }
        let sorted = items.sorted()
        var lines: [String] = []
        for name in sorted.prefix(200) {
            var isDirectory: ObjCBool = false
            fm.fileExists(atPath: path + "/" + name, isDirectory: &isDirectory)
            lines.append((isDirectory.boolValue ? "[目录] " : "        ") + name)
        }
        if items.count > 200 { lines.append("…共 \(items.count) 项") }
        return lines.isEmpty ? "(空目录)" : truncate(lines.joined(separator: "\n"))
    }

    private static func searchFiles(_ arguments: [String: Any], mode: SessionPermissionMode) -> String {
        guard let pattern = arguments["pattern"] as? String,
              let root = arguments["root"] as? String else { return "缺少 pattern 或 root 参数" }
        guard isAllowed(root, mode: mode) else { return "搜索根目录不在允许范围内：\(root)" }
        guard let enumerator = FileManager.default.enumerator(atPath: root) else {
            return "无法遍历：\(root)"
        }
        var hits: [String] = []
        let lowered = pattern.lowercased()
        for case let relative as String in enumerator {
            if relative.lowercased().contains(lowered) {
                hits.append(root + "/" + relative)
                if hits.count >= 50 { break }
            }
        }
        return hits.isEmpty ? "未找到匹配 \(pattern)" : truncate(hits.joined(separator: "\n"))
    }

    // MARK: - 辅助

    private static func parse(_ raw: String) -> [String: Any]? {
        guard let data = raw.data(using: .utf8),
              let object = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else {
            return nil
        }
        return object
    }

    private static func truncate(_ text: String) -> String {
        guard text.count > outputLimit else { return text }
        return String(text.prefix(outputLimit)) + "\n…（已截断，原长 \(text.count) 字符）"
    }

    private static func shellQuote(_ value: String) -> String {
        "'" + value.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }

    static var allowedRoots: [String] {
        let fm = FileManager.default
        var roots: [String] = []
        if let documents = fm.urls(for: .documentDirectory, in: .userDomainMask).first {
            roots.append(documents.path)
        }
        if let support = fm.urls(for: .applicationSupportDirectory, in: .userDomainMask).first {
            roots.append(support.path)
        }
        roots.append(NSTemporaryDirectory())
        return roots
    }

    static func isAllowed(_ path: String, mode: SessionPermissionMode) -> Bool {
        if mode == .full { return true }
        let standardized = URL(fileURLWithPath: path).standardizedFileURL.path
        return allowedRoots.contains { standardized == $0 || standardized.hasPrefix($0 + "/") }
    }
}
