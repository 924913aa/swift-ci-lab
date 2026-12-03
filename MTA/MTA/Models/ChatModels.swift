import Foundation

enum ChatRole: String, Codable {
    case system
    case user
    case assistant
    case tool
}

struct ToolCall: Identifiable, Codable, Hashable {
    var id: String
    var name: String
    var arguments: String
}

struct ChatMessage: Identifiable, Codable, Hashable {
    var id: UUID = UUID()
    var role: ChatRole
    var content: String = ""
    var toolCalls: [ToolCall]?
    var toolCallID: String?
    var toolName: String?
    var createdAt: Date = Date()
}

enum SessionPermissionMode: String, Codable, Hashable {
    case restricted
    case full

    var title: String {
        switch self {
        case .restricted: return "受限模式"
        case .full: return "全权限"
        }
    }

    var detail: String {
        switch self {
        case .restricted: return "仅允许白名单命令，读写限沙盒"
        case .full: return "AI 可执行任意命令、访问任意路径"
        }
    }
}

struct SessionPermission {
    var mode: SessionPermissionMode

    static let allowedPrefixes = [
        "git ", "ls", "cat ", "rg ", "grep ", "find ",
        "python3 ", "node ", "npm ", "pip3 ",
        "wc", "head", "tail", "file "
    ]

    static let forbiddenPaths = [
        "/var/jb", "/usr/bin", "/private/var/containers/Bundle",
        "/System", "/usr/libexec"
    ]

    func allows(command: String) -> Bool {
        switch mode {
        case .full:
            return true
        case .restricted:
            let trimmed = command.trimmingCharacters(in: .whitespaces)
            guard Self.allowedPrefixes.contains(where: { trimmed.hasPrefix($0) }) else { return false }
            return !Self.forbiddenPaths.contains { trimmed.contains($0) }
        }
    }
}

struct Conversation: Identifiable, Codable, Hashable {
    var id: UUID = UUID()
    var title: String = "新会话"
    var messages: [ChatMessage] = []
    var updatedAt: Date = Date()
    var model: String = ""
    var permissionMode: SessionPermissionMode = .restricted
}

struct ProviderConfig: Codable {
    var baseURL: String = "https://api.openai.com/v1"
    var model: String = "gpt-4o-mini"
    var temperature: Double = 0.3

    static let defaultsKey = "mta.provider.config"

    static func load() -> ProviderConfig {
        guard let data = UserDefaults.standard.data(forKey: defaultsKey),
              let config = try? JSONDecoder().decode(ProviderConfig.self, from: data) else {
            return ProviderConfig()
        }
        return config
    }

    func save() {
        guard let data = try? JSONEncoder().encode(self) else { return }
        UserDefaults.standard.set(data, forKey: ProviderConfig.defaultsKey)
    }
}

enum ProviderEvent {
    case delta(String)
    case toolCall(ToolCall)
}
