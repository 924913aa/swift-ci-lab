import SwiftUI

struct SettingsView: View {
    @EnvironmentObject private var state: AppState
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ZStack {
                Theme.background.ignoresSafeArea()
                ScrollView {
                    VStack(alignment: .leading, spacing: 18) {
                        rootsCard
                        aboutCard
                    }
                    .padding(18)
                }
            }
            .navigationTitle("设置")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("完成") { dismiss() }
                        .foregroundColor(Theme.cyan)
                }
            }
        }
        .tint(Theme.cyan)
    }

    private var rootsCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionTitle(text: "扫描根目录")
            ForEach(state.roots.indices, id: \.self) { index in
                Text(state.roots[index].path)
                    .font(Theme.monoSmall)
                    .foregroundColor(Theme.textSecondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(10)
                    .background(RoundedRectangle(cornerRadius: 10).fill(Color.black.opacity(0.25)))
            }
            Button {
                Task { await state.rescan() }
            } label: {
                Label("重新扫描", systemImage: "arrow.clockwise")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundColor(Theme.cyan)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .background(Capsule().fill(Theme.cyan.opacity(0.12)))
                    .overlay(Capsule().stroke(Theme.cyan.opacity(0.4), lineWidth: 1))
            }
        }
        .glassCard()
    }

    private var aboutCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            SectionTitle(text: "关于")
            Text("MT Agent 1.0.0 · 方案一/二骨架")
                .font(.system(size: 12, weight: .medium))
                .foregroundColor(Theme.textPrimary)
            Text("运行时会话、任务执行依赖私有 entitlements，只有 TrollStore 侧载才能拿到；App Store / TestFlight 签名下无法 spawn 任意二进制。")
                .font(.system(size: 11))
                .foregroundColor(Theme.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .glassCard()
        .padding(.bottom, 20)
    }
}
