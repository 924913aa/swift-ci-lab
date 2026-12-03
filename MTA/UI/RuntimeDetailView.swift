import SwiftUI

struct RuntimeDetailView: View {
    let entry: RuntimeEntry
    @EnvironmentObject private var state: AppState
    @State private var rawManifest: String?

    private var install: InstallBlock? { entry.manifest?.install }
    private var accent: Color { Theme.color(for: entry.state) }

    private var componentItems: [ComponentItem] {
        (entry.manifest?.components ?? [:])
            .sorted { $0.key < $1.key }
            .map { ComponentItem(name: $0.key, version: $0.value) }
    }

    var body: some View {
        ZStack {
            Theme.background.ignoresSafeArea()
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    header
                    componentsSection
                    contractSection
                    probeSection
                    integritySection
                    manifestSection
                }
                .padding(.horizontal, 18)
                .padding(.vertical, 14)
            }
        }
        .navigationTitle(entry.displayName)
        .navigationBarTitleDisplayMode(.inline)
        .task { rawManifest = ManifestLoader.rawText(from: entry.manifestPath) }
    }

    // MARK: - 头部

    private var header: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 12) {
                ZStack {
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .fill(accent.opacity(0.16))
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .stroke(accent.opacity(0.45), lineWidth: 1)
                    Image(systemName: RuntimeCatalog.symbolName(for: entry.directoryName))
                        .font(.system(size: 20, weight: .semibold))
                        .foregroundColor(accent)
                }
                .frame(width: 52, height: 52)
                .neonGlow(accent, radius: 14, opacity: 0.4)

                VStack(alignment: .leading, spacing: 5) {
                    Text(entry.displayName)
                        .font(.system(size: 20, weight: .bold, design: .rounded))
                        .foregroundColor(Theme.textPrimary)
                    HStack(spacing: 7) {
                        StateBadge(state: entry.state)
                        Text("\(entry.fileCount) 文件 · \(entry.sizeText)")
                            .font(.system(size: 10))
                            .foregroundColor(Theme.textTertiary)
                    }
                }
                Spacer(minLength: 0)
            }

            Text(entry.url.path)
                .font(Theme.monoSmall)
                .foregroundColor(Theme.textTertiary)
                .lineLimit(2)

            if let note = entry.note {
                HStack(spacing: 6) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.system(size: 11))
                    Text(note).font(.system(size: 11))
                }
                .foregroundColor(accent)
            }
        }
        .glassCard()
    }

    // MARK: - 组件

    private var componentsSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionTitle(text: "组件版本")
            let components = entry.manifest?.components ?? [:]
            if components.isEmpty {
                Text("manifest 未声明 components")
                    .font(Theme.monoSmall)
                    .foregroundColor(Theme.textTertiary)
            } else {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 130), spacing: 8)], alignment: .leading, spacing: 8) {
                    ForEach(componentItems) { item in
                        HStack(spacing: 5) {
                            Text(item.name)
                                .font(.system(size: 11, weight: .medium))
                                .foregroundColor(Theme.textSecondary)
                            Spacer(minLength: 2)
                            Text(item.version)
                                .font(Theme.monoSmall)
                                .foregroundColor(Theme.cyan)
                        }
                        .padding(.horizontal, 9)
                        .padding(.vertical, 7)
                        .background(RoundedRectangle(cornerRadius: 9).fill(Color.white.opacity(0.04)))
                        .overlay(RoundedRectangle(cornerRadius: 9).stroke(Color.white.opacity(0.09), lineWidth: 1))
                    }
                }
            }
        }
    }

    // MARK: - 安装契约

    private var contractSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionTitle(text: "安装契约")
            VStack(alignment: .leading, spacing: 12) {
                KeyValueRow(key: "PATH 注入", value: pathText)
                KeyValueRow(key: "环境变量", value: environmentText)
                KeyValueRow(key: "探活命令", value: probeText)
                if let required = install?.requiredPaths, !required.isEmpty {
                    KeyValueRow(key: "必检路径", value: required.joined(separator: "\n"))
                }
                if let signs = install?.signPaths, !signs.isEmpty {
                    KeyValueRow(key: "签名清单", value: signs.joined(separator: "\n"))
                }
                if let minimum = entry.manifest?.minimumIOS {
                    KeyValueRow(key: "最低 iOS", value: minimum)
                }
                if let format = entry.manifest?.format {
                    KeyValueRow(key: "格式版本", value: "format \(format)")
                }
            }
            .glassCard()
        }
    }

    private var pathText: String {
        guard let entries = install?.pathEntries, !entries.isEmpty else { return "" }
        return entries.joined(separator: "  →  ")
    }

    private var environmentText: String {
        guard let environment = install?.environment, !environment.isEmpty else { return "" }
        return environment.sorted { $0.key < $1.key }.map { "\($0.key)=\($0.value)" }.joined(separator: "\n")
    }

    private var probeText: String {
        guard let probe = install?.probe, let executable = probe.executable else { return "" }
        let args = probe.arguments?.joined(separator: " ") ?? ""
        let expect = probe.contains.map { "  ⇒ 期望包含 “\($0)”" } ?? ""
        return [executable, args].filter { !$0.isEmpty }.joined(separator: " ") + expect
    }

    // MARK: - 探活

    private var probeSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionTitle(text: "探活")
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 10) {
                    Button {
                        Task { await state.probe(entry) }
                    } label: {
                        Label("运行探活", systemImage: "bolt.fill")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundColor(Theme.cyan)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 8)
                            .background(Capsule().fill(Theme.cyan.opacity(0.12)))
                            .overlay(Capsule().stroke(Theme.cyan.opacity(0.4), lineWidth: 1))
                    }
                    .disabled(install?.probe?.executable == nil)

                    if let result = state.probeResults[entry.id] {
                        Text(result.matched ? "匹配通过" : "未匹配（exit \(result.exitCode)）")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundColor(result.matched ? Theme.ok : Theme.amber)
                    }
                }

                if let result = state.probeResults[entry.id] {
                    Text(result.output)
                        .font(Theme.monoSmall)
                        .foregroundColor(Theme.textSecondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(10)
                        .background(RoundedRectangle(cornerRadius: 10).fill(Color.black.opacity(0.28)))
                }
            }
            .glassCard()
        }
    }

    // MARK: - 完整性

    private var integritySection: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionTitle(text: "完整性指纹")
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 10) {
                    smallButton("登记指纹", color: Theme.violet) {
                        Task { await state.registerIntegrity(entry) }
                    }
                    smallButton("校验", color: Theme.cyan) {
                        Task { await state.verifyIntegrity(entry) }
                    }
                }
                Text(state.integritySummaries[entry.id] ?? "尚未进行指纹校验")
                    .font(Theme.monoSmall)
                    .foregroundColor(Theme.textSecondary)

                if entry.totalBytes > 500_000_000 {
                    Text("该运行时体积较大，首次登记需要逐文件计算 SHA256，请耐心等待。")
                        .font(.system(size: 10))
                        .foregroundColor(Theme.textTertiary)
                }
            }
            .glassCard()
        }
    }

    private func smallButton(_ title: String, color: Color, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 12, weight: .semibold))
                .foregroundColor(color)
                .padding(.horizontal, 12)
                .padding(.vertical, 7)
                .background(Capsule().fill(color.opacity(0.12)))
                .overlay(Capsule().stroke(color.opacity(0.35), lineWidth: 1))
        }
    }

    // MARK: - 原始 manifest

    private var manifestSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionTitle(text: "原始 manifest.json")
            if let rawManifest {
                DisclosureGroup {
                    Text(rawManifest)
                        .font(Theme.monoSmall)
                        .foregroundColor(Theme.textSecondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.top, 8)
                } label: {
                    Text("展开查看 \(entry.directoryName)/manifest.json")
                        .font(.system(size: 12))
                        .foregroundColor(Theme.textSecondary)
                }
                .tint(Theme.cyan)
                .glassCard()
            } else {
                Text("未找到 manifest.json")
                    .font(Theme.monoSmall)
                    .foregroundColor(Theme.textTertiary)
                    .glassCard()
            }
        }
        .padding(.bottom, 20)
    }
}

private struct ComponentItem: Identifiable {
    let name: String
    let version: String
    var id: String { name }
}
