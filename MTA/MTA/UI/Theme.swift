import SwiftUI

extension Color {
    init(hex: UInt32, alpha: Double = 1) {
        self.init(
            .sRGB,
            red: Double((hex >> 16) & 0xFF) / 255,
            green: Double((hex >> 8) & 0xFF) / 255,
            blue: Double(hex & 0xFF) / 255,
            opacity: alpha
        )
    }
}

enum Theme {
    static let background = LinearGradient(
        colors: [Color(hex: 0x05070F), Color(hex: 0x0A1030), Color(hex: 0x170B2B)],
        startPoint: .topLeading,
        endPoint: .bottomTrailing
    )

    static let cyan = Color(hex: 0x3EF3E0)
    static let magenta = Color(hex: 0xFF62D6)
    static let violet = Color(hex: 0x8C7BFF)
    static let amber = Color(hex: 0xFFC24D)
    static let danger = Color(hex: 0xFF6B6B)
    static let ok = Color(hex: 0x52F2A6)

    static let cardFill = Color.white.opacity(0.055)
    static let cardStroke = Color.white.opacity(0.11)
    static let textPrimary = Color.white.opacity(0.94)
    static let textSecondary = Color.white.opacity(0.56)
    static let textTertiary = Color.white.opacity(0.34)

    static let mono = Font.system(size: 12, weight: .medium, design: .monospaced)
    static let monoSmall = Font.system(size: 11, weight: .regular, design: .monospaced)

    static func color(for state: RuntimeState) -> Color {
        switch state {
        case .ready: return ok
        case .broken: return danger
        case .unknown: return violet
        }
    }
}

struct GlassCard: ViewModifier {
    var padding: CGFloat = 16

    func body(content: Content) -> some View {
        content
            .padding(padding)
            .background(
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .fill(Theme.cardFill)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .stroke(Theme.cardStroke, lineWidth: 1)
            )
    }
}

extension View {
    func glassCard(padding: CGFloat = 16) -> some View {
        modifier(GlassCard(padding: padding))
    }

    func neonGlow(_ color: Color, radius: CGFloat = 12, opacity: Double = 0.5) -> some View {
        shadow(color: color.opacity(opacity), radius: radius, x: 0, y: 0)
    }
}

struct StateBadge: View {
    let state: RuntimeState

    var body: some View {
        let color = Theme.color(for: state)
        Text(state.label)
            .font(.system(size: 10, weight: .semibold))
            .foregroundColor(color)
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(
                Capsule().fill(color.opacity(0.14))
            )
            .overlay(
                Capsule().stroke(color.opacity(0.45), lineWidth: 1)
            )
    }
}

struct SectionTitle: View {
    let text: String

    var body: some View {
        HStack(spacing: 8) {
            Rectangle().fill(Theme.cyan).frame(width: 3, height: 12).neonGlow(Theme.cyan, radius: 6, opacity: 0.6)
            Text(text)
                .font(.system(size: 13, weight: .semibold))
                .foregroundColor(Theme.textSecondary)
            Spacer()
        }
    }
}

struct KeyValueRow: View {
    let key: String
    let value: String

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(key)
                .font(.system(size: 11, weight: .semibold))
                .foregroundColor(Theme.textTertiary)
            Text(value.isEmpty ? "—" : value)
                .font(Theme.monoSmall)
                .foregroundColor(Theme.textPrimary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
