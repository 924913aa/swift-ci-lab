import SwiftUI

struct RuntimeListView: View {
    @EnvironmentObject private var state: AppState
    private enum ActiveSheet: String, Identifiable {
        case settings
        case chat
        var id: String { rawValue }
    }
    @State private var activeSheet: ActiveSheet?

    var body: some View {
        NavigationStack {
            ZStack {
                Theme.background.ignoresSafeArea()
                ScrollView {
                    VStack(spacing: 18) {
                        header
                        summaryStrip
                        environmentCard
                        if state.entries.isEmpty {
                            emptyState
                        } else {
                            runtimeList
                        }
                        footer
                    }
                    .padding(.horizontal, 18)
                    .padding(.top, 8)
                    .padding(.bottom, 28)
                }
                .refreshable { await state.rescan() }
            }
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button { activeSheet = .chat } label: {
                        Image(systemName: "bubble.left.and.bubble.right.fill")
                            .foregroundColor(Theme.cyan)
                    }
                }
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button { activeSheet = .settings } label: {
                        Image(systemName: "slider.horizontal.3")
                            .foregroundColor(Theme.cyan)
                    }
                }
            }
            .sheet(item: $activeSheet) { sheet in
                switch sheet {
                case .settings:
                    SettingsView().environmentObject(state)
                case .chat:
                    ChatView()
                }
            }
            .overlay(alignment: .bottom) {
                if let banner = state.banner {
                    Text(banner)
                        .font(.system(size: 12))
                        .foregroundColor(Theme.danger)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 8)
                        .background(Capsule().fill(Theme.danger.opacity(0.12)))
                        .padding(.bottom, 16)
                }
            }
        }
        .tint(Theme.cyan)
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("MT AGENT / RUNTIME CONSOLE")
                .font(Theme.monoSmall)
                .foregroundColor(Theme.cyan.opacity(0.85))
                .neonGlow(Theme.cyan, radius: 8, opacity: 0.4)

            Text("开发能力")
                .font(.system(size: 30, weight: .bold, design: .rounded))
                .foregroundColor(Theme.textPrimary)

            Text("扫描本地运行时目录，解析 manifest 契约，校验探活与完整性。")
                .font(.system(size: 12))
                .foregroundColor(Theme.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.top, 12)
    }

    private var summaryStrip: some View {
        HStack(spacing: 10) {
            statChip(title: "就绪", value: "\(state.readyCount)/\(state.entries.count)", color: Theme.ok)
            statChip(title: "异常", value: "\(state.issueCount)", color: Theme.amber)
            statChip(title: "占用", value: state.totalSizeText, color: Theme.violet)
        }
    }

    private func statChip(title: String, value: String, color: Color) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(.system(size: 10, weight: .semibold))
                .foregroundColor(Theme.textTertiary)
            Text(value)
                .font(.system(size: 15, weight: .semibold, design: .rounded))
                .foregroundColor(color)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassCard(padding: 12)
    }

    private var runtimeList: some View {
        VStack(spacing: 10) {
            SectionTitle(text: "运行时目录")
            ForEach(state.entries) { entry in
                NavigationLink {
                    RuntimeDetailView(entry: entry).environmentObject(state)
                } label: {
                    RuntimeCard(entry: entry)
                }
                .buttonStyle(.plain)
            }
        }
    }

    private var emptyState: some View {
        VStack(spacing: 10) {
            Image(systemName: "shippingbox")
                .font(.system(size: 30))
                .foregroundColor(Theme.violet)
            Text("未发现运行时")
                .font(.system(size: 15, weight: .semibold))
                .foregroundColor(Theme.textPrimary)
            Text("把 ExtractedTools 文件夹放进 App 的 Documents 目录（文件 App → 我的 iPhone → MT Agent），下拉刷新即可。")
                .font(.system(size: 12))
                .foregroundColor(Theme.textSecondary)
                .multilineTextAlignment(.center)
        }
        .padding(.vertical, 26)
        .frame(maxWidth: .infinity)
        .glassCard()
    }

    private var footer: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(state.lastScan == nil ? "尚未扫描" : "上次扫描 \(state.lastScan!.formatted(date: .omitted, time: .standard))")
                .font(Theme.monoSmall)
                .foregroundColor(Theme.textTertiary)
            if state.isScanning {
                HStack(spacing: 8) {
                    ProgressView().tint(Theme.cyan)
                    Text("正在扫描…").font(Theme.monoSmall).foregroundColor(Theme.textSecondary)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.top, 8)
    }
}

struct RuntimeCard: View {
    let entry: RuntimeEntry

    var body: some View {
        let color = Theme.color(for: entry.state)
        HStack(spacing: 13) {
            ZStack {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(color.opacity(0.16))
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .stroke(color.opacity(0.4), lineWidth: 1)
                Image(systemName: RuntimeCatalog.symbolName(for: entry.directoryName))
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundColor(color)
            }
            .frame(width: 40, height: 40)
            .neonGlow(color, radius: 10, opacity: 0.35)

            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 8) {
                    Text(entry.displayName)
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundColor(Theme.textPrimary)
                    StateBadge(state: entry.state)
                }
                Text(entry.versionText)
                    .font(Theme.monoSmall)
                    .foregroundColor(Theme.textSecondary)
                    .lineLimit(1)
                HStack(spacing: 10) {
                    Text("\(entry.fileCount) 文件")
                    Text(entry.sizeText)
                }
                .font(.system(size: 10))
                .foregroundColor(Theme.textTertiary)
            }

            Spacer(minLength: 0)
            Image(systemName: "chevron.right")
                .font(.system(size: 11, weight: .semibold))
                .foregroundColor(Theme.textTertiary)
        }
        .glassCard(padding: 13)
        .overlay(alignment: .leading) {
            Capsule()
                .fill(color.opacity(0.9))
                .frame(width: 2.5)
                .padding(.vertical, 14)
                .neonGlow(color, radius: 8, opacity: 0.7)
        }
    }

    private var environmentCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionTitle(text: "开发环境")

            Text("Python、Node、CoreTools 独立可用；BuildTools、OLLVM 依赖 Theos；Theos 需要 clang-16、ld、ldid 与 iPhoneOS SDK。")
                .font(.system(size: 12))
                .foregroundColor(Theme.textSecondary)
                .fixedSize(horizontal: false, vertical: true)

            HStack(spacing: 6) {
                Text("PATH")
                    .font(Theme.monoSmall)
                    .foregroundColor(Theme.cyan)
                Text("\(RuntimeEnvironment.resolvedBinPaths(entries: state.entries).count) 个运行时 bin + 系统路径")
                    .font(.system(size: 11))
                    .foregroundColor(Theme.textSecondary)
            }

            if state.entries.isEmpty {
                Text("未检测到 ManagedRuntimes 或 Documents/ExtractedTools")
                    .font(.system(size: 11))
                    .foregroundColor(Theme.amber)
            }

            ForEach(state.entries.filter { !RuntimeEnvironment.dependencyNotes(for: $0, all: state.entries).isEmpty }) { entry in
                VStack(alignment: .leading, spacing: 3) {
                    Text(entry.displayName)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundColor(Theme.textPrimary)
                    ForEach(RuntimeEnvironment.dependencyNotes(for: entry, all: state.entries), id: \.self) { note in
                        Text("· \(note)")
                            .font(.system(size: 11))
                            .foregroundColor(Theme.amber)
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassCard()
    }

}
