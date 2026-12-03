import Foundation
import SwiftUI

@MainActor
final class ChatEngine: ObservableObject {
    @Published var conversation = Conversation()
    @Published var isStreaming = false
    @Published var streamText = ""
    @Published var errorText: String?
    @Published var pendingApproval: ToolCall?
    @Published var toolsEnabled = true
    @Published var requireApproval = true
    @Published var permissionAlert = false

    @Published var config = ProviderConfig.load()
    @Published var apiKey = ""
    @Published var conversations: [Conversation] = []

    private let provider = OpenAIProvider()
    private let store = ChatStore()
    private let permissions = PermissionStore.shared
    private var currentTask: Task<Void, Never>?
    private var approvalResult: Bool?

    init() {
        apiKey = Keychain.get(Keychain.apiKeyAccount) ?? ""
        conversations = store.loadAll()
        if let saved = conversations.first {
            conversation = saved
        }
        permissions.setConversation(id: conversation.id, mode: conversation.permissionMode)
        if let dbError = permissions.lastError {
            errorText = "权限数据库不可用：\(dbError)。权限模式将无法追溯，请检查 Application Support 目录。"
        }
    }

    var hasKey: Bool { !apiKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    private static let systemPrompt = """
你运行在 iPhone 上的 MT Agent 里，是一个会动手的编码助手。
规则：
1. 先读再改，不要凭空猜文件内容；路径一律用绝对路径。
2. 能用工具验证的事就去验证，不要把“应该可以”当结论。
3. 命令执行可能因设备权限失败，失败时如实说明，不要伪造输出。
4. 只在 App 沙盒目录（Documents / Application Support / tmp）内读写文件。
5. 回复简洁，中文优先；代码块用 ``` 包裹。
"""

    func saveSettings() {
        config.save()
        Keychain.set(apiKey.trimmingCharacters(in: .whitespacesAndNewlines), for: Keychain.apiKeyAccount)
    }

    func setPermissionMode(_ mode: SessionPermissionMode) {
        guard conversation.permissionMode != mode else { return }
        conversation.permissionMode = mode
        permissions.setConversation(id: conversation.id, mode: mode)
        appendMessage(ChatMessage(
            role: .system,
            content: "[系统] 本会话权限已切换为\(mode.title)模式。"
        ))
        permissionAlert = false
        errorText = nil
        persist()
    }

    func newConversation() {
        stop()
        conversation = Conversation()
        streamText = ""
        errorText = nil
        permissions.setConversation(id: conversation.id, mode: conversation.permissionMode)
    }

    func open(_ target: Conversation) {
        stop()
        conversation = target
        streamText = ""
        errorText = nil
        permissions.setConversation(id: target.id, mode: target.permissionMode)
    }

    func delete(_ target: Conversation) {
        store.delete(target)
        conversations.removeAll { $0.id == target.id }
        if conversation.id == target.id {
            conversation = conversations.first ?? Conversation()
        }
    }

    func start(_ text: String) {
        guard !isStreaming else { return }
        currentTask = Task { [weak self] in
            await self?.send(text)
            self?.currentTask = nil
        }
    }

    func stop() {
        currentTask?.cancel()
        currentTask = nil
        isStreaming = false
        streamText = ""
    }

    func send(_ text: String) async {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !isStreaming else { return }
        guard hasKey else {
            errorText = "还没有配置 API Key，去设置里填一下。"
            return
        }

        if conversation.title == "新会话" {
            conversation.title = String(trimmed.prefix(18))
        }
        if !conversation.messages.contains(where: { $0.role == .system }) {
            let prompt = ChatMessage(role: .system, content: Self.systemPrompt)
            conversation.messages.insert(prompt, at: 0)
            permissions.record(message: prompt, conversationID: conversation.id, mode: conversation.permissionMode)
        }
        appendMessage(ChatMessage(role: .user, content: trimmed))
        persist()
        await runLoop(depth: 0)
    }

    private func runLoop(depth: Int) async {
        guard depth < 5 else {
            errorText = "工具调用层数超过上限（5 层），已停止。"
            return
        }

        isStreaming = true
        streamText = ""
        errorText = nil

        var assistantText = ""
        var calls: [ToolCall] = []

        let stream = provider.stream(
            config: config,
            apiKey: apiKey,
            messages: conversation.messages,
            tools: toolsEnabled ? ToolCatalog.definitions : []
        )

        do {
            for try await event in stream {
                if Task.isCancelled { break }
                switch event {
                case .delta(let text):
                    assistantText += text
                    streamText = assistantText
                case .toolCall(let call):
                    calls.append(call)
                }
            }
        } catch {
            if Task.isCancelled {
                isStreaming = false
                streamText = ""
                return
            }
            errorText = error.localizedDescription
            isStreaming = false
            streamText = ""
            persist()
            return
        }

        if Task.isCancelled {
            isStreaming = false
            streamText = ""
            return
        }

        if !assistantText.isEmpty || !calls.isEmpty {
            appendMessage(ChatMessage(
                role: .assistant,
                content: assistantText,
                toolCalls: calls.isEmpty ? nil : calls
            ))
        }
        streamText = ""
        isStreaming = false
        persist()

        guard !calls.isEmpty else { return }

        for call in calls {
            let allowed = requireApproval ? await requestApproval(for: call) : true
            if allowed {
                let callCopy = call
                let permission = SessionPermission(mode: conversation.permissionMode)
                let outcome = await Task.detached(priority: .userInitiated) {
                    ToolExecutor.run(callCopy, permission: permission)
                }.value
                if outcome.denied {
                    permissionAlert = true
                    errorText = outcome.text
                }
                appendMessage(ChatMessage(
                    role: .tool,
                    content: outcome.text,
                    toolCallID: call.id,
                    toolName: call.name
                ))
            } else {
                appendMessage(ChatMessage(
                    role: .tool,
                    content: "用户拒绝执行此工具调用。",
                    toolCallID: call.id,
                    toolName: call.name
                ))
            }
            persist()
        }

        if Task.isCancelled { return }
        await runLoop(depth: depth + 1)
    }

    private func requestApproval(for call: ToolCall) async -> Bool {
        approvalResult = nil
        pendingApproval = call
        while approvalResult == nil {
            try? await Task.sleep(nanoseconds: 100_000_000)
        }
        let allowed = approvalResult ?? false
        approvalResult = nil
        pendingApproval = nil
        return allowed
    }

    func resolveApproval(_ allowed: Bool) {
        guard pendingApproval != nil, approvalResult == nil else { return }
        approvalResult = allowed
        pendingApproval = nil
    }

    private func appendMessage(_ message: ChatMessage) {
        conversation.messages.append(message)
        permissions.record(message: message, conversationID: conversation.id, mode: conversation.permissionMode)
    }

    private func persist() {
        permissions.setConversation(id: conversation.id, mode: conversation.permissionMode)
        conversation.updatedAt = Date()
        conversation.model = config.model
        store.save(conversation)
        conversations.removeAll { $0.id == conversation.id }
        conversations.insert(conversation, at: 0)
    }
}
