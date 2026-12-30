import SwiftUI

struct WithOnlySwitch: View {
    let only: Bool
    /// Drawn smaller, with the same touch height.
    var compact = false
    let select: (Bool) -> Void

    var body: some View {
        HStack(spacing: compact ? 0 : 2) {
            ForEach([false, true], id: \.self) { option in
                PeopleSegment(title: option ? "Only" : "With", selected: only == option, compact: compact) {
                    Haptics.tick()
                    select(option)
                }
                .accessibilityLabel(option ? "Only them" : "With them")
                .accessibilityHint(option ? "Photos of just these people" : "Photos that include them, others too")
            }
        }
        .padding(.horizontal, 3)
        .background { Color.clear.barGlass(Capsule()).frame(height: compact ? 32 : nil) }
    }
}

struct PeopleSegment: View {
    let title: String
    let selected: Bool
    var compact = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .font((compact ? Font.caption : .footnote).weight(.bold))
                .foregroundStyle(.white.opacity(selected ? 1 : 0.72))
                .padding(.horizontal, 8)
                .frame(minWidth: compact ? Tokens.tapTarget : 58, minHeight: compact ? 26 : 34)
                .background { Capsule().fill(.white.opacity(selected ? 0.24 : 0)) }
                .frame(minHeight: Tokens.tapTarget)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}
