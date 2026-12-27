import SwiftUI

extension Color {
    nonisolated init(hex: UInt32, opacity: Double = 1) {
        self.init(
            .sRGB,
            red: Double((hex >> 16) & 0xFF) / 255,
            green: Double((hex >> 8) & 0xFF) / 255,
            blue: Double(hex & 0xFF) / 255,
            opacity: opacity)
    }
}

/// "Ambient glass" tokens (spec §3).
enum Tokens {
    // Ground
    static let ground = Color(hex: 0x05070D)
    static let groundWarm = Color(hex: 0x0A0608)
    static let solidGlass = Color(hex: 0x1C1C1E)  // Reduce Transparency fallback
    static let fallbackAccent = Color(hex: 0xFF8A4C)
    /// What Search recognized, in the words and on the chips.
    static let searchPerson = Color(hex: 0x7FD6DE)
    static let searchPlace = Color(hex: 0xFF9DB4)
    static let searchTime = Color(hex: 0xB9C4FF)
    static let searchSubject = Color(hex: 0xFFD48A)
    static let searchType = Color(hex: 0xA8E6A1)

    // Glass
    static let glassFill = Color.white.opacity(0.10)
    static let glassStroke = Color.white.opacity(0.22)
    static let glassStrokeStrong = Color.white.opacity(0.30)

    // Text
    static let textPrimary = Color.white
    static let textSecondary = Color.white.opacity(0.72)  // ≥ 4.5:1 on #05070D and on dark glass
    static let textTertiary = Color.white.opacity(0.60)

    // Radii
    static let radiusCard: CGFloat = 28
    static let radiusTile: CGFloat = 16
    static let radiusTileSmall: CGFloat = 8

    // Layout
    static let tapTarget: CGFloat = 44
    static let sidebarWidth: CGFloat = 248

    // Year palette (dots, trips, slabs) — saturated, readable on near-black.
    static let yearColors: [Color] = [
        Color(hex: 0xFF8A4C), Color(hex: 0x5AC8FA), Color(hex: 0xFFD60A), Color(hex: 0xBF5AF2),
        Color(hex: 0x30D158), Color(hex: 0xFF375F), Color(hex: 0x64D2FF), Color(hex: 0xFF9F0A),
        Color(hex: 0x0A84FF), Color(hex: 0xAC8E68),
    ]
    static func yearColor(_ year: Int) -> Color {
        yearColors[((year % yearColors.count) + yearColors.count) % yearColors.count]
    }
}

extension Font {
    /// Thin system face used for large titles.
    static func display(_ size: CGFloat = 56) -> Font { .system(size: size, weight: .thin) }
    static let label = Font.system(.footnote, design: .default).weight(.semibold)
    static let labelCaps = Font.system(.caption, design: .default).weight(.semibold)
}

extension Text {
    /// Large titles scale with Dynamic Type.
    func titleStyle(_ size: CGFloat = 56, casing: Text.Case? = .lowercase, lines: Int = 2) -> some View {
        modifier(TitleStyle(size: size, casing: casing, lines: lines))
            .accessibilityLabel(self)
    }

    func sectionTitleStyle() -> some View {
        titleStyle(32).accessibilityAddTraits(.isHeader)
    }
}

extension View {
    /// 12–13 pt semibold all-caps with +1.5 tracking.
    func capsLabel() -> some View {
        font(.labelCaps).textCase(.uppercase).tracking(1.6).foregroundStyle(Tokens.textSecondary)
    }

    func tabular() -> some View { monospacedDigit() }

    /// Text over photos must sit on dark glass or carry a shadow (contrast rule).
    func photoTextShadow() -> some View { shadow(color: .black.opacity(0.6), radius: 6, y: 1) }
}

private struct TitleStyle: ViewModifier {
    let size: CGFloat
    let casing: Text.Case?
    let lines: Int
    @ScaledMetric(relativeTo: .largeTitle) private var scale: CGFloat = 1
    func body(content: Content) -> some View {
        content
            .font(.display(min(size * scale, size * 1.6)))
            .tracking(-0.5)
            .foregroundStyle(Tokens.textPrimary)
            .textCase(casing)
            .minimumScaleFactor(0.6)
            .lineLimit(lines)
    }
}
