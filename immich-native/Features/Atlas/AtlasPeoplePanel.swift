import SwiftUI

struct AtlasPeopleButton: View {
    let people: [PersonInfo]
    let pick: PersonTimeline.Together
    let expanded: Bool
    let action: () -> Void
    var showsOnly = false

    var body: some View {
        let picked = pick.ids.compactMap { id in people.first { $0.id == id } }
        let faces = pick.isEmpty ? Array(people.prefix(3)) : Array(picked.prefix(3))
        let prefix = showsOnly && pick.only ? "Only " : "With "
        let label =
            pick.isEmpty
            ? "Everyone"
            : pick.ids.count >= 3
                ? prefix + "\(pick.ids.count) people" : prefix + PeopleNames.joined(picked.map(\.displayName))
        Button(action: action) {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 8) {
                    avatars(faces)
                    Text(label).lineLimit(1)
                }
                avatars(faces)
            }
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(Color.black)
            .padding(.horizontal, 12)
            .frame(minWidth: Tokens.tapTarget, minHeight: Tokens.tapTarget)
            .background(.white, in: Capsule())
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .hoverEffect(.highlight)
        .accessibilityLabel(label)
        .accessibilityHint(expanded ? "Closes people filter" : "Opens people filter")
        .accessibilityAddTraits(expanded ? .isSelected : [])
    }

    private func avatars(_ people: [PersonInfo]) -> some View {
        HStack(spacing: -6) {
            ForEach(people) { person in
                PersonAvatar(personId: person.id, size: 22)
                    .overlay(Circle().strokeBorder(.white, lineWidth: 1))
            }
        }
        .background(.black.opacity(0.35), in: Capsule())
        .accessibilityHidden(true)
    }
}

struct AtlasPeoplePanel: View {
    let people: [PersonInfo]
    let pick: PersonTimeline.Together
    let pendingPerson: String?
    let toggle: (String) -> Void
    let setOnly: (Bool) -> Void
    var disabledIDs: Set<String> = []

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if !pick.isEmpty {
                let names = pick.ids.compactMap { id in people.first { $0.id == id }?.displayName }
                HStack(spacing: 8) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text((pick.only ? "Only " : "With ") + PeopleNames.joined(names))
                            .capsLabel()
                            .lineLimit(2)
                            .accessibilityAddTraits(.isHeader)
                        Text(pick.only ? "Just them, no one else named" : "Others can be in them too")
                            .font(.caption)
                            .foregroundStyle(Tokens.textSecondary)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    WithOnlySwitch(only: pick.only, select: setOnly)
                }
                .padding(.horizontal, 14)
            }
            ScrollView(.horizontal) {
                LazyHStack(alignment: .top, spacing: 8) {
                    ForEach(people) { person in face(person) }
                }
                .padding(.horizontal, 12)
            }
            .scrollIndicators(.hidden)
            .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.vertical, 12)
        .glass(cornerRadius: 24)
    }

    private func face(_ person: PersonInfo) -> some View {
        let selected = pick.ids.contains(person.id)
        let pending = person.id == pendingPerson
        let dimmed = !selected && disabledIDs.contains(person.id)
        return Button {
            toggle(person.id)
        } label: {
            VStack(spacing: 4) {
                PersonAvatar(personId: person.id, size: 46)
                    .overlay {
                        Circle().strokeBorder(.white.opacity(selected ? 1 : 0.2), lineWidth: selected ? 2 : 1)
                    }
                    .overlay {
                        if pending {
                            Circle().fill(.black.opacity(0.6))
                            ProgressView().tint(.white).controlSize(.small)
                        }
                    }
                Text(person.displayName)
                    .font(.caption2.weight(selected ? .bold : .medium))
                    .lineLimit(1)
            }
            .foregroundStyle(.white)
            .frame(width: 62)
            .frame(minHeight: Tokens.tapTarget)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .hoverEffect(.highlight)
        .disabled(dimmed)
        .opacity(dimmed ? 0.3 : 1)
        .accessibilityLabel(person.displayName)
        .accessibilityValue(pending ? "Loading photos" : "")
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}
