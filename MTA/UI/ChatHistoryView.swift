import SwiftUI

struct ChatHistoryView: View {
    @EnvironmentObject private var engine: ChatEngine

    var body: some View {
        ZStack {
            Theme.background.ignoresSafeArea()
            ScrollView {
                LazyVStack(spacing: 10) {
                    if engine.conversations.isEmpty {
                        Text("还没有会话")
                            .font(.system(size: 12))
                            .foregroundColor(Theme.textTertiary)
                            .padding(.top, 40)
                    }
                    ForEach(engine.conversations) { item in
                        Button {
                            engine.open(item)
                        } label: {
                            row(item)
                        }
                        .buttonStyle(.plain)
                        .contextMenu {
                            Button(role: .destructive) {
                                engine.delete(item)
                            } label: {
                                Label("删除", systemImage: "trash")
                            }
                        }
                    }
                }
                .padding(18)
            }
        }
        .navigationTitle("会话")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .navigationBarTrailing) {
                Button {
                    engine.newConversation()
                } label: {
                    Image(systemName: "plus").foregroundColor(Theme.cyan)
                }
            }
        }
    }

    private func row(_ item: Conversation) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                Text(item.title)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundColor(item.id == engine.conversation.id ? Theme.cyan : Theme.textPrimary)
                    .lineLimit(1)
                Spacer(minLength: 0)
                Text("\(item.messages.count) 条")
                    .font(.system(size: 10))
                    .foregroundColor(Theme.textTertiary)
            }
            Text(item.updatedAt.formatted(date: .abbreviated, time: .shortened))
                .font(Theme.monoSmall)
                .foregroundColor(Theme.textTertiary)
            if let last = item.messages.last(where: { $0.role == .assistant || $0.role == .user }) {
                Text(last.content.prefix(60))
                    .font(.system(size: 11))
                    .foregroundColor(Theme.textSecondary)
                    .lineLimit(1)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassCard(padding: 12)
        .overlay(
            RoundedRectangle(cornerRadius: 18)
                .stroke(item.id == engine.conversation.id ? Theme.cyan.opacity(0.4) : Color.clear, lineWidth: 1)
        )
    }
}
