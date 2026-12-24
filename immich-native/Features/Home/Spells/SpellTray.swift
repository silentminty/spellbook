import SwiftUI

/// The spells that aren't on Home, in a small glass tray under the edit bar. Tapping one puts it back.
/// Those the library can't show yet are dimmed, with the reason. It knows nothing about the layout under it.
struct SpellTray: View {
    let items: [SpellPreferences.Arrangement.TrayItem]
    let onPick: (SpellID) -> Void

    @ScaledMetric(relativeTo: .callout) private var titleSize: CGFloat = 16

    private static let shape = RoundedRectangle(cornerRadius: 28, style: .continuous)

    var body: some View {
        Group {
            if items.isEmpty {
                Text("Every spell is on Home")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Tokens.textSecondary)
                    .frame(maxWidth: .infinity, minHeight: Tokens.tapTarget)
                    .padding(8)
                    .liquidGlass(in: Self.shape, interactive: false)
            } else {
                // Only as tall as it needs to be, and scrolling once there isn't room, also on a short screen.
                ViewThatFits(in: .vertical) {
                    rows.liquidGlass(in: Self.shape, interactive: false)
                    ScrollView { rows }
                        .scrollIndicators(.hidden)
                        .clipShape(Self.shape)
                        .liquidGlass(in: Self.shape, interactive: false)
                }
                .frame(maxHeight: 420, alignment: .top)
            }
        }
    }

    private var rows: some View {
        VStack(spacing: 2) {
            ForEach(items, id: \.spell) { row($0) }
        }
        .padding(8)
    }

    private func row(_ item: SpellPreferences.Arrangement.TrayItem) -> some View {
        Button { onPick(item.spell) } label: {
            HStack(spacing: 12) {
                Image(systemName: SpellLore.emblem(item.spell))
                    .font(.system(size: 17, weight: .semibold))
                    .frame(width: 36, height: 36)
                    .background(.white.opacity(0.12), in: Circle())
                VStack(alignment: .leading, spacing: 1) {
                    Text(item.spell.title).font(.system(size: titleSize, weight: .bold))
                    if let reason = item.reason {
                        Text(reason).font(.footnote)
                    }
                }
                Spacer(minLength: 0)
                if item.reason == nil {
                    Image(systemName: "plus.circle.fill")
                        .font(.system(size: 20))
                        .foregroundStyle(Tokens.fallbackAccent)
                }
            }
            .foregroundStyle(.white.opacity(item.reason == nil ? 1 : 0.45))
            .padding(.horizontal, 10)
            .frame(maxWidth: .infinity, minHeight: 52, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(item.reason != nil)
        .accessibilityLabel([item.spell.title, item.reason].compactMap(\.self).joined(separator: ", "))
        .accessibilityHint(item.reason == nil ? "Puts it on Home" : "")
    }
}
