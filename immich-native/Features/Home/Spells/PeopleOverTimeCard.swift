import SwiftUI

/// People over time: the most photographed named people, bobbing, with their names under. Opens People.
struct PeopleOverTimeCard: View {
    let size: SpellTileSize
    @Environment(Session.self) private var session
    @Environment(\.castSpell) private var cast

    private static let limit = 5

    /// Title over a row of up to five people; `names` puts first names under the faces.
    private func row(_ people: [PersonInfo], avatar: CGFloat, names: Bool) -> some View {
        VStack(alignment: .leading, spacing: names ? 12 : 8) {
            VStack(alignment: .leading, spacing: 2) {
                // The spell's icon, like Years ago today's and Palette's cards: before the count on the large
                // tile, before the title on the wide one (it has no room for another line).
                if size == .large {
                    Label {
                        Text("\(session.people.named.count.formatted()) people")
                    } icon: {
                        Image(systemName: SpellLore.emblem(.peopleOverTime))
                    }
                    .labelStyle(SpellKickerLabelStyle())
                    .font(.footnote.weight(.semibold)).foregroundStyle(Tokens.textSecondary)
                    .lineLimit(1)
                }
                Label {
                    Text("People over time").font((size == .large ? Font.title3 : .headline).weight(.heavy)).tracking(-0.4)
                        .foregroundStyle(.white)
                } icon: {
                    if size != .large {
                        Image(systemName: SpellLore.emblem(.peopleOverTime)).font(.footnote.weight(.semibold))
                            .foregroundStyle(Tokens.textSecondary)
                    }
                }
                .labelStyle(SpellKickerLabelStyle())
                .lineLimit(1).minimumScaleFactor(0.8)
            }
            .padding(.top, size.chipClearance)
            HStack(alignment: .top, spacing: 0) {
                ForEach(Array(people.enumerated()), id: \.element.id) { i, p in
                    VStack(spacing: 6) {
                        face(p, size: avatar, index: i)
                        if names { Text(p.name).font(.caption.weight(.semibold)).foregroundStyle(.white.opacity(0.85)).lineLimit(1) }
                    }
                    .frame(maxWidth: .infinity)
                }
                // Keep the avatars the same size when fewer than five people are named.
                ForEach(0..<max(0, Self.limit - people.count), id: \.self) { _ in Color.clear.frame(maxWidth: .infinity, maxHeight: 1) }
            }
        }
        .padding(.horizontal, 16).padding(.top, 14)
    }

    /// Small tile: three overlapping faces top-leading, the title and first names at the bottom.
    private func stack(_ people: [PersonInfo]) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: -14) {
                ForEach(Array(people.prefix(3).enumerated()), id: \.element.id) { i, p in
                    face(p, size: 48, index: i).zIndex(Double(3 - i))
                }
            }
            Spacer(minLength: 6)
            Label {
                Text("People").font(.subheadline.weight(.heavy)).foregroundStyle(.white)
            } icon: {
                Image(systemName: SpellLore.emblem(.peopleOverTime)).foregroundStyle(Tokens.textSecondary)
            }
            .labelStyle(SpellKickerLabelStyle())
            Text(people.prefix(3).map { $0.name.split(separator: " ").first.map(String.init) ?? $0.name }.joined(separator: ", "))
                .font(.footnote).foregroundStyle(Tokens.textSecondary).lineLimit(1)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .padding(14)
    }

    private func face(_ p: PersonInfo, size: CGFloat, index i: Int) -> some View {
        PersonAvatar(personId: p.id, size: size)
            .overlay(Circle().strokeBorder(Color.white.opacity(0.35), lineWidth: 1.5))
            .bob(amplitude: 4, period: 3.2 + Double(i) * 0.4, phase: Double(i) * 0.3)
    }

    var body: some View {
        let people = Array(session.people.named.prefix(Self.limit))
        Button {
            cast(.peopleOverTime)
        } label: {
            SpellCardShell(size: size) {
                switch size {
                case .large: row(people, avatar: 60, names: true)
                case .wide: row(people, avatar: 42, names: false)
                case .small: stack(people)
                }
            }
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(size.labelPrefix)People over time: \(people.map(\.name).joined(separator: ", "))")
        .accessibilityAddTraits(.isButton)
    }
}
