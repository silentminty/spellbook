import SwiftUI

/// Glass surface: white 8–14% fill, blur, 1 px stroke at 18–30%.
/// Reduce Transparency switches it to solid #1C1C1E.
struct GlassBackground<S: InsettableShape>: ViewModifier {
    var shape: S
    var fill: Double = 0.10
    var stroke: Double = 0.22
    var interactive = false
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    func body(content: Content) -> some View {
        if reduceTransparency {
            content
                .background(Tokens.solidGlass, in: shape)
                .overlay(shape.strokeBorder(Color.white.opacity(0.18), lineWidth: 1))
        } else {
            content
                .background {
                    shape.fill(.ultraThinMaterial)
                        .overlay(shape.fill(Color.white.opacity(fill)))
                }
                .overlay(shape.strokeBorder(Color.white.opacity(stroke), lineWidth: 1))
        }
    }
}

extension View {
    func glass(cornerRadius: CGFloat = Tokens.radiusCard, fill: Double = 0.10, stroke: Double = 0.22) -> some View {
        modifier(
            GlassBackground(
                shape: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous), fill: fill, stroke: stroke))
    }

    func glassCapsule(fill: Double = 0.10, stroke: Double = 0.22) -> some View {
        modifier(GlassBackground(shape: Capsule(style: .continuous), fill: fill, stroke: stroke))
    }

    func glassCircle(fill: Double = 0.10) -> some View {
        modifier(GlassBackground(shape: Circle(), fill: fill))
    }

    /// System Liquid Glass for floating controls (falls back to solid on Reduce Transparency).
    @ViewBuilder func liquidGlass<S: Shape>(in shape: S, tint: Color? = nil, interactive: Bool = true) -> some View {
        modifier(LiquidGlassModifier(shape: shape, tint: tint, interactive: interactive))
    }
}

private struct LiquidGlassModifier<S: Shape>: ViewModifier {
    let shape: S
    let tint: Color?
    let interactive: Bool
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    func body(content: Content) -> some View {
        if reduceTransparency {
            content.background(Tokens.solidGlass, in: shape)
                .overlay(shape.stroke(Color.white.opacity(0.18), lineWidth: 1))
        } else {
            content.glassEffect(glass, in: shape)
        }
    }

    private var glass: Glass {
        var g = Glass.regular
        if let tint { g = g.tint(tint.opacity(0.35)) }
        if interactive { g = g.interactive() }
        return g
    }
}

/// Round glass icon button with a 44 pt target.
struct GlassIconButton: View {
    let systemName: String
    let label: String
    var size: CGFloat = 44
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.system(size: size * 0.38, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: size, height: size)
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .glassCircle(fill: 0.12)
        .accessibilityLabel(label)
        .hoverEffect(.highlight)
    }
}

/// Pill chip (filters, captions).
struct Chip: View {
    let text: String
    var systemImage: String? = nil
    var selected = false
    var accent: Color = Tokens.fallbackAccent

    var body: some View {
        HStack(spacing: 6) {
            if let systemImage { Image(systemName: systemImage).font(.caption.weight(.bold)) }
            Text(text).font(.label).lineLimit(1)
        }
        .foregroundStyle(selected ? .black : .white)
        .padding(.horizontal, 12)
        .frame(minHeight: 32)
        .background {
            if selected { Capsule().fill(accent) }
        }
        .glassCapsule(fill: selected ? 0 : 0.12)
    }
}

/// Dark chip for text on photos (meets 4.5:1 regardless of the photo).
struct PhotoChip<Content: View>: View {
    @ViewBuilder var content: Content
    var body: some View {
        HStack(spacing: 6) { content }
            .font(.label)
            .foregroundStyle(.white)
            .padding(.horizontal, 12)
            .padding(.vertical, 7)
            .background(Capsule().fill(Color.black.opacity(0.55)))
            .overlay(Capsule().strokeBorder(Color.white.opacity(0.18), lineWidth: 1))
    }
}

/// Glass confirmation surface used by delete flows.
struct GlassPanel<Content: View>: View {
    @ViewBuilder var content: Content
    var body: some View {
        VStack(alignment: .leading, spacing: 14) { content }
            .padding(20)
            .glass(cornerRadius: Tokens.radiusCard, fill: 0.12)
    }
}
