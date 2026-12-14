import SwiftUI

/// People over time: the most photographed named people, bobbing, with their names under. Opens People.
struct PeopleOverTimeCard: View {
    @Environment(Session.self) private var session
    @Environment(Router.self) private var router

    private static let limit = 5

    var body: some View {
        let people = Array(session.people.named.prefix(Self.limit))
        Button {
            Haptics.tap()
            router.go(.people)
        } label: {
            SpellCardShell(height: 150) {
                VStack(alignment: .leading, spacing: 12) {
                    Text("People over time").font(.title3.weight(.heavy)).tracking(-0.4).foregroundStyle(.white)
                    HStack(alignment: .top, spacing: 0) {
                        ForEach(Array(people.enumerated()), id: \.element.id) { i, p in
                            VStack(spacing: 6) {
                                PersonAvatar(personId: p.id, size: 56)
                                    .overlay(Circle().strokeBorder(Color.white.opacity(0.35), lineWidth: 1.5))
                                    .bob(amplitude: 4, period: 3.2 + Double(i) * 0.4, phase: Double(i) * 0.3)
                                Text(p.name).font(.caption.weight(.semibold)).foregroundStyle(.white.opacity(0.85)).lineLimit(1)
                            }
                            .frame(maxWidth: .infinity)
                        }
                        // Keep the avatars the same size when fewer than five people are named.
                        ForEach(0..<max(0, Self.limit - people.count), id: \.self) { _ in Color.clear.frame(maxWidth: .infinity, maxHeight: 1) }
                    }
                }
                .padding(.horizontal, 16).padding(.top, 16)
            }
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("People over time: \(people.map(\.name).joined(separator: ", "))")
        .accessibilityAddTraits(.isButton)
    }
}
