import SwiftUI

struct WithOnlySwitch: View {
    let only: Bool
    let select: (Bool) -> Void

    var body: some View {
        HStack(spacing: 2) {
            ForEach([false, true], id: \.self) { option in
                PeopleSegment(title: option ? "Only" : "With", selected: only == option) {
                    Haptics.tick()
                    select(option)
                }
                .accessibilityLabel(option ? "Only them" : "With them")
                .accessibilityHint(option ? "Photos of just these people" : "Photos that include them, others too")
            }
        }
        .padding(.horizontal, 3)
        .barGlass(Capsule())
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
