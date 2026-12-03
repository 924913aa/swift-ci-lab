import SwiftUI

struct MarkdownText: View {
    let text: String

    private struct Segment: Identifiable {
        let id: Int
        let isCode: Bool
        let content: String
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(segments) { segment in
                if segment.isCode {
                    ScrollView(.horizontal, showsIndicators: false) {
                        Text(segment.content)
                            .font(Theme.monoSmall)
                            .foregroundColor(Theme.textPrimary)
                            .padding(10)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(RoundedRectangle(cornerRadius: 8).fill(Color.black.opacity(0.35)))
                } else if !segment.content.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    Text(inline(segment.content))
                        .font(.system(size: 14))
                        .foregroundColor(Theme.textPrimary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }

    private var segments: [Segment] {
        let parts = text.components(separatedBy: "```")
        return parts.enumerated().map { index, part in
            var content = part
            if index % 2 == 1, let firstBreak = content.firstIndex(of: "\n") {
                content = String(content[content.index(after: firstBreak)...])
            }
            return Segment(id: index, isCode: index % 2 == 1, content: content)
        }
    }

    private func inline(_ raw: String) -> AttributedString {
        let options = AttributedString.MarkdownParsingOptions(interpretedSyntax: .inlineOnlyPreservingWhitespace)
        return (try? AttributedString(markdown: raw, options: options)) ?? AttributedString(raw)
    }
}

struct ChatView: View {
    @EnvironmentObject private var engine: ChatEngine
    @State private var draft = ""
    @State private var showSettings = false
    @State private var showFullConfirm = false
    @FocusState private var inputFocused: Bool

    var body: some View {
        NavigationStack {
            ZStack {
                Theme.background.ignoresSafeArea()
                VStack(spacing: 0) {
                    permissionBar
                    ScrollViewReader { proxy in
                        ScrollView {
                            LazyVStack(alignment: .leading, spacing: 12) {
                                if engine.conversation.messages.filter({ $0.role != .system }).isEmpty, engine.streamText.isEmpty {
                                    welcomeCard
                                }
                                ForEach(engine.conversation.messages.filter { $0.role != .system }) { message in
                                    messageView(message).id(message.id)
                                }
                                if !engine.streamText.isEmpty {
                                    assistantBubble(engine.streamText, streaming: true)
                                }
                                if let error = engine.errorText {
                                    VStack(alignment: .leading, spacing: 8) {
                                        Text(error)
                                            .font(.system(size: 12))
                                            .foregroundColor(Theme.danger)
                                            .fixedSize(horizontal: false, vertical: true)
                                        if engine.permissionAlert {
                                            Button {
                                                showFullConfirm = true
                                            } label: {
                                                Label("开启全权限", systemImage: "lock.open.fill")
                                                    .font(.system(size: 11, weight: .semibold))
                                            }
                                            .buttonStyle(.borderedProminent)
                                            .tint(Theme.amber)
                                        }
                                    }
                                    .padding(10)
                                    .glassCard(padding: 10)
                                }
                            }
                            .padding(16)
                        }
                        .onChange(of: engine.conversation.messages.count) { _ in
                            if let last = engine.conversation.messages.last {
                                withAnimation { proxy.scrollTo(last.id, anchor: .bottom) }
                            }
                        }
                        .onChange(of: engine.streamText) { _ in
                            if let last = engine.conversation.messages.last {
                                withAnimation { proxy.scrollTo(last.id, anchor: .bottom) }
                            }
                        }
                    }
                    inputBar
                }
            }
            .navigationTitle(engine.conversation.title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    NavigationLink {
                        ChatHistoryView()
                    } label: {
                        Image(systemName: "clock.arrow.circlepath").foregroundColor(Theme.cyan)
                    }
                }
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button { showSettings = true } label: {
                        Image(systemName: "slider.horizontal.3").foregroundColor(Theme.cyan)
                    }
                }
            }
            .sheet(isPresented: $showSettings) {
                ChatSettingsView().environmentObject(engine)
            }
            .confirmationDialog("开启全权限？", isPresented: $showFullConfirm, titleVisibility: .visible) {
                Button("开启全权限") { engine.setPermissionMode(.full) }
                Button("取消", role: .cancel) { }
            } message: {
                Text("此会话中 AI 将能执行任意命令，包括访问系统目录和修改文件。仅在信任当前任务时开启。")
            }
            .alert("允许执行工具？", isPresented: approvalBinding) {
                Button("拒绝", role: .cancel) { engine.resolveApproval(false) }
                Button("执行") { engine.resolveApproval(true) }
            } message: {
                Text(approvalText)
            }
        }
        .tint(Theme.cyan)
    }

    private var permissionBar: some View {
        let isFull = engine.conversation.permissionMode == .full
        return HStack(spacing: 10) {
            Image(systemName: isFull ? "lock.open.fill" : "lock.fill")
                .font(.system(size: 12))
                .foregroundColor(isFull ? Theme.amber : Theme.textTertiary)
            VStack(alignment: .leading, spacing: 2) {
                Text("会话权限 · \(engine.conversation.permissionMode.title)")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundColor(isFull ? Theme.amber : Theme.textSecondary)
                Text(engine.conversation.permissionMode.detail)
                    .font(.system(size: 9))
                    .foregroundColor(Theme.textTertiary)
            }
            Spacer()
            Toggle("", isOn: Binding(
                get: { isFull },
                set: { newValue in
                    if newValue {
                        showFullConfirm = true
                    } else {
                        engine.setPermissionMode(.restricted)
                    }
                }
            ))
            .labelsHidden()
            .tint(Theme.amber)
            .scaleEffect(0.8)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 6)
        .background(
            RoundedRectangle(cornerRadius: 10)
                .strokeBorder(isFull ? Theme.amber : Color.white.opacity(0.12), lineWidth: isFull ? 1.5 : 1)
                .background(RoundedRectangle(cornerRadius: 10).fill(Color.black.opacity(0.2)))
        )
        .padding(.horizontal, 16)
        .padding(.top, 8)
    }

    private var approvalBinding: Binding<Bool> {
        Binding(
            get: { engine.pendingApproval != nil },
            set: { if !$0 { engine.resolveApproval(false) } }
        )
    }

    private var approvalText: String {
        guard let call = engine.pendingApproval else { return "" }
        return "\(call.name)\n\(call.arguments.prefix(400))"
    }

    @ViewBuilder
    private func messageView(_ message: ChatMessage) -> some View {
        switch message.role {
        case .user:
            HStack {
                Spacer(minLength: 40)
                Text(message.content)
                    .font(.system(size: 14))
                    .foregroundColor(.white)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 9)
                    .background(
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .fill(Theme.violet.opacity(0.28))
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .stroke(Theme.violet.opacity(0.5), lineWidth: 1)
                    )
            }
        case .assistant:
            assistantBubble(message.content, streaming: false, calls: message.toolCalls)
        case .tool:
            VStack(alignment: .leading, spacing: 4) {
                Text("工具结果 · \(message.toolName ?? "tool")")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundColor(Theme.cyan.opacity(0.8))
                Text(message.content)
                    .font(Theme.monoSmall)
                    .foregroundColor(Theme.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 10).fill(Color.black.opacity(0.3)))
        case .system:
            EmptyView()
        }
    }

    private func assistantBubble(_ text: String, streaming: Bool, calls: [ToolCall]? = nil) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            if !text.isEmpty {
                MarkdownText(text: text)
            }
            if let calls, !calls.isEmpty {
                ForEach(calls) { call in
                    HStack(spacing: 6) {
                        Image(systemName: "wrench.fill").font(.system(size: 9))
                        Text(call.name).font(Theme.monoSmall)
                    }
                    .foregroundColor(Theme.amber)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 5)
                    .background(Capsule().fill(Theme.amber.opacity(0.12)))
                }
            }
            if streaming {
                HStack(spacing: 6) {
                    ProgressView().tint(Theme.cyan).scaleEffect(0.7)
                    Text("生成中").font(.system(size: 10)).foregroundColor(Theme.textTertiary)
                }
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassCard(padding: 12)
    }

    private var inputBar: some View {
        VStack(spacing: 0) {
            Divider().background(Color.white.opacity(0.08))
            HStack(alignment: .bottom, spacing: 10) {
                TextField("描述任务，或直接让我改代码…", text: $draft, axis: .vertical)
                    .lineLimit(1...5)
                    .font(.system(size: 14))
                    .foregroundColor(Theme.textPrimary)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 9)
                    .background(RoundedRectangle(cornerRadius: 14).fill(Color.white.opacity(0.06)))
                    .focused($inputFocused)

                Button {
                    if engine.isStreaming {
                        engine.stop()
                    } else {
                        let text = draft
                        draft = ""
                        engine.start(text)
                    }
                } label: {
                    Image(systemName: engine.isStreaming ? "stop.circle.fill" : "arrow.up.circle.fill")
                        .font(.system(size: 26))
                        .foregroundColor(canSend ? Theme.cyan : Theme.textTertiary)
                }
                .disabled(!canSend && !engine.isStreaming)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
        }
        .background(Color.black.opacity(0.25))
    }

    private var canSend: Bool {
        !draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private var welcomeCard: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 8) {
                Image(systemName: "terminal.fill")
                    .foregroundColor(Theme.cyan)
                Text("MT AGENT / ON-DEVICE")
                    .font(Theme.monoSmall)
                    .foregroundColor(Theme.cyan.opacity(0.9))
            }

            VStack(alignment: .leading, spacing: 6) {
                Text("能动手的编码助手")
                    .font(.system(size: 24, weight: .bold, design: .rounded))
                    .foregroundColor(Theme.textPrimary)
                Text("连上模型后直接对话。需要时我会调用工具读写文件、执行命令，并把每一步结果交给你看。")
                    .font(.system(size: 13))
                    .foregroundColor(Theme.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            HStack(spacing: 8) {
                Circle()
                    .fill(engine.hasKey ? Theme.cyan : Theme.amber)
                    .frame(width: 6, height: 6)
                Text(engine.hasKey ? "模型已配置 · \(engine.config.model)" : "还没配置模型，先填 Base URL 和 API Key")
                    .font(.system(size: 12))
                    .foregroundColor(engine.hasKey ? Theme.textSecondary : Theme.amber)
            }

            HStack(spacing: 10) {
                Button {
                    showSettings = true
                } label: {
                    Label(engine.hasKey ? "模型设置" : "配置模型", systemImage: "bolt.fill")
                        .font(.system(size: 13, weight: .semibold))
                        .padding(.horizontal, 14)
                        .padding(.vertical, 9)
                        .background(Capsule().fill(Theme.cyan.opacity(0.16)))
                        .overlay(Capsule().strokeBorder(Theme.cyan.opacity(0.5), lineWidth: 1))
                }
                .foregroundColor(Theme.cyan)

                Button {
                    engine.newConversation()
                } label: {
                    Label("新会话", systemImage: "plus.bubble")
                        .font(.system(size: 13, weight: .semibold))
                        .padding(.horizontal, 14)
                        .padding(.vertical, 9)
                        .background(Capsule().fill(Color.white.opacity(0.06)))
                }
                .foregroundColor(Theme.textSecondary)
            }

            VStack(alignment: .leading, spacing: 8) {
                Text("可以先试试")
                    .font(.system(size: 11))
                    .foregroundColor(Theme.textSecondary.opacity(0.8))
                ForEach(["检查本机已安装的运行时", "写一个 SwiftUI 登录页", "解释这段报错并给修复方案"], id: \.self) { prompt in
                    Button {
                        draft = prompt
                        inputFocused = true
                    } label: {
                        HStack(spacing: 8) {
                            Image(systemName: "arrow.up.right")
                                .font(.system(size: 10))
                                .foregroundColor(Theme.cyan.opacity(0.8))
                            Text(prompt)
                                .font(.system(size: 13))
                                .foregroundColor(Theme.textPrimary)
                            Spacer(minLength: 0)
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 10)
                        .background(RoundedRectangle(cornerRadius: 10).fill(Color.white.opacity(0.05)))
                    }
                }
            }
        }
        .padding(18)
        .glassCard(padding: 18)
    }

}
