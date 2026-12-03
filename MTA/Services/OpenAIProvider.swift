import Foundation

enum ProviderError: LocalizedError {
    case badURL
    case http(Int, String)
    case empty

    var errorDescription: String? {
        switch self {
        case .badURL: return "接口地址无效，检查 Base URL"
        case .http(let code, let body): return "HTTP \(code)：\(body.prefix(300))"
        case .empty: return "响应为空"
        }
    }
}

struct OpenAIProvider {
    func stream(
        config: ProviderConfig,
        apiKey: String,
        messages: [ChatMessage],
        tools: [[String: Any]]
    ) -> AsyncThrowingStream<ProviderEvent, Error> {
        AsyncThrowingStream { continuation in
            let task = Task {
                do {
                    guard let url = Self.completionsURL(base: config.baseURL) else {
                        throw ProviderError.badURL
                    }

                    var request = URLRequest(url: url)
                    request.httpMethod = "POST"
                    request.timeoutInterval = 120
                    request.setValue("application/json", forHTTPHeaderField: "Content-Type")
                    request.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")

                    var body: [String: Any] = [
                        "model": config.model,
                        "stream": true,
                        "temperature": config.temperature,
                        "messages": Self.encode(messages: messages)
                    ]
                    if !tools.isEmpty { body["tools"] = tools }
                    request.httpBody = try JSONSerialization.data(withJSONObject: body)

                    let (bytes, response) = try await URLSession.shared.bytes(for: request)
                    guard let http = response as? HTTPURLResponse else { throw ProviderError.empty }
                    guard (200...299).contains(http.statusCode) else {
                        var detail = ""
                        for try await line in bytes.lines { detail += line; if detail.count > 600 { break } }
                        throw ProviderError.http(http.statusCode, detail)
                    }

                    var pending: [Int: (id: String, name: String, arguments: String)] = [:]

                    for try await line in bytes.lines {
                        guard line.hasPrefix("data:") else { continue }
                        let payload = line.dropFirst(5).trimmingCharacters(in: .whitespaces)
                        if payload == "[DONE]" { break }
                        guard let data = payload.data(using: .utf8),
                              let object = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
                              let choices = object["choices"] as? [[String: Any]],
                              let delta = choices.first?["delta"] as? [String: Any] else { continue }

                        if let text = delta["content"] as? String, !text.isEmpty {
                            continuation.yield(.delta(text))
                        }

                        if let calls = delta["tool_calls"] as? [[String: Any]] {
                            for call in calls {
                                let index = call["index"] as? Int ?? 0
                                var entry: (id: String, name: String, arguments: String) = pending[index] ?? (id: "", name: "", arguments: "")
                                if let id = call["id"] as? String, !id.isEmpty { entry.id = id }
                                if let function = call["function"] as? [String: Any] {
                                    if let name = function["name"] as? String, !name.isEmpty { entry.name = name }
                                    if let arguments = function["arguments"] as? String { entry.arguments += arguments }
                                }
                                pending[index] = entry
                            }
                        }
                    }

                    for (_, entry) in pending.sorted(by: { $0.key < $1.key }) where !entry.name.isEmpty {
                        continuation.yield(.toolCall(ToolCall(
                            id: entry.id.isEmpty ? UUID().uuidString : entry.id,
                            name: entry.name,
                            arguments: entry.arguments
                        )))
                    }
                    continuation.finish()
                } catch {
                    continuation.finish(throwing: error)
                }
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }

    private static func completionsURL(base: String) -> URL? {
        var trimmed = base.trimmingCharacters(in: .whitespacesAndNewlines)
        while trimmed.hasSuffix("/") { trimmed.removeLast() }
        if trimmed.hasSuffix("/chat/completions") { return URL(string: trimmed) }
        return URL(string: trimmed + "/chat/completions")
    }

    private static func encode(messages: [ChatMessage]) -> [[String: Any]] {
        messages.map { message in
            switch message.role {
            case .assistant:
                var dict: [String: Any] = ["role": "assistant", "content": message.content]
                if let calls = message.toolCalls, !calls.isEmpty {
                    dict["tool_calls"] = calls.map { call in
                        [
                            "id": call.id,
                            "type": "function",
                            "function": ["name": call.name, "arguments": call.arguments]
                        ] as [String: Any]
                    }
                    if message.content.isEmpty { dict["content"] = NSNull() }
                }
                return dict
            case .tool:
                return [
                    "role": "tool",
                    "tool_call_id": message.toolCallID ?? "",
                    "content": message.content
                ]
            default:
                return ["role": message.role.rawValue, "content": message.content]
            }
        }
    }
}
