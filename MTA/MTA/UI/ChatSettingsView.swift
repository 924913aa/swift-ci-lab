import SwiftUI

struct ChatSettingsView: View {
    @EnvironmentObject private var engine: ChatEngine
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ZStack {
                Theme.background.ignoresSafeArea()
                ScrollView {
                    VStack(alignment: .leading, spacing: 18) {
                        providerCard
                        toolsCard
                        aboutCard
                    }
                    .padding(18)
                }
            }
            .navigationTitle("助手设置")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("保存") {
                        engine.saveSettings()
                        dismiss()
                    }
                    .foregroundColor(Theme.cyan)
                }
            }
        }
        .tint(Theme.cyan)
    }

    private var providerCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionTitle(text: "模型接口")
            field(title: "Base URL", text: $engine.config.baseURL, placeholder: "https://api.openai.com/v1")
            field(title: "模型", text: $engine.config.model, placeholder: "gpt-4o-mini")
            VStack(alignment: .leading, spacing: 5) {
                Text("API Key")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundColor(Theme.textTertiary)
                SecureField("sk-…", text: $engine.apiKey)
                    .font(Theme.monoSmall)
                    .foregroundColor(Theme.textPrimary)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .padding(10)
                    .background(RoundedRectangle(cornerRadius: 9).fill(Color.white.opacity(0.05)))
            }
            Text("只存 Keychain，不写 UserDefaults。任何 OpenAI 兼容接口都能用（DeepSeek、GLM、Moonshot、OpenRouter…）。")
                .font(.system(size: 10))
                .foregroundColor(Theme.textTertiary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .glassCard()
    }

    private var toolsCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionTitle(text: "工具调用")
            Toggle(isOn: $engine.toolsEnabled) {
                VStack(alignment: .leading, spacing: 3) {
                    Text("允许模型调用工具").font(.system(size: 13, weight: .medium)).foregroundColor(Theme.textPrimary)
                    Text("命令执行、读写文件、列目录、搜索文件").font(.system(size: 10)).foregroundColor(Theme.textSecondary)
                }
            }
            .tint(Theme.cyan)

            Toggle(isOn: $engine.requireApproval) {
                VStack(alignment: .leading, spacing: 3) {
                    Text("执行前逐次确认").font(.system(size: 13, weight: .medium)).foregroundColor(Theme.textPrimary)
                    Text("关掉后模型可直接执行，风险自负").font(.system(size: 10)).foregroundColor(Theme.textSecondary)
                }
            }
            .tint(Theme.cyan)

            Text("工具只在 App 沙盒目录（Documents / Application Support / tmp）内读写；执行命令需要真机私有权限，否则会返回失败。")
                .font(.system(size: 10))
                .foregroundColor(Theme.textTertiary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .glassCard()
    }

    private var aboutCard: some View {
        VStack(alignment: .leading, spacing: 6) {
            SectionTitle(text: "说明")
            Text("会话保存在 Application Support/Conversations，一行一个 JSON。流式接口走 SSE，工具调用按 OpenAI function calling 格式。")
                .font(.system(size: 11))
                .foregroundColor(Theme.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .glassCard()
        .padding(.bottom, 20)
    }

    private func field(title: String, text: Binding<String>, placeholder: String) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(title)
                .font(.system(size: 11, weight: .semibold))
                .foregroundColor(Theme.textTertiary)
            TextField(placeholder, text: text)
                .font(Theme.monoSmall)
                .foregroundColor(Theme.textPrimary)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .padding(10)
                .background(RoundedRectangle(cornerRadius: 9).fill(Color.white.opacity(0.05)))
        }
    }
}
