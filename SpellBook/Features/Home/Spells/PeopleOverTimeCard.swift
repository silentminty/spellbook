import SwiftUI

/// People over time: a portrait strip of your most photographed people, one recent photo each, faces on one
/// line; the spotlight moves along every few seconds, widening one and showing their name. Tapping a face opens the
/// People page on that person.
struct PeopleOverTimeCard: View {
    let size: SpellTileSize
    @Environment(Session.self) private var session
    @Environment(Router.self) private var router
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.motionRests) private var rests
    @Environment(\.spellTileRadius) private var radiusOverride
    @Environment(\.padHoleObject) private var padHoleObject
    @State private var focus = 0
    @State private var onScreen = false
    @State private var tiles = Tiles()
    /// Says that the card is on Home at all.
    @State private var card = SpellTile()

    /// One for each face, because each opens its own page.
    private final class Tiles {
        private var known: [String: SpellTile] = [:]

        /// A flight home may have made one already, for someone who wasn't in the row.
        func tile(for id: String, router: Router) -> SpellTile {
            if let tile = known[id] { return tile }
            let tile = router.tile(of: .peopleOverTime, part: id) ?? SpellTile()
            known[id] = tile
            return tile
        }
    }

    private static let limit = 5

    // MARK: Portrait strip

    private var stripPeople: [PersonInfo] {
        Self.strip(
            session.people.named, limit: size == .small ? 3 : Self.limit, lastSeen: session.people.lastSeen?.personID)
    }

    /// The first `limit` people. Someone further down whose page was just open takes the last place.
    nonisolated static func strip(_ named: [PersonInfo], limit: Int, lastSeen: String?) -> [PersonInfo] {
        let first = Array(named.prefix(limit))
        guard named.count > limit, let guest = named.dropFirst(limit).first(where: { $0.id == lastSeen }) else {
            return first
        }
        return first.dropLast() + [guest]
    }

    var body: some View {
        let people = stripPeople
        return SpellCardShell(size: size, glass: false) {
            HStack(spacing: 0) {
                if size == .wide {
                    VStack(alignment: .leading, spacing: 2) {
                        Label("People", systemImage: SpellLore.emblem(.peopleOverTime))
                            .labelStyle(SpellKickerLabelStyle())
                            .font(.footnote.weight(.semibold)).foregroundStyle(Tokens.textSecondary)
                        Text("People over time").font(.headline.weight(.heavy)).tracking(-0.4).foregroundStyle(.white)
                            .lineLimit(2).minimumScaleFactor(0.8)
                    }
                    .padding(.horizontal, 14)
                    .frame(width: 124, alignment: .leading)
                    .frame(maxHeight: .infinity)
                    .background(Tokens.solidGlass)
                    .accessibilityHidden(true)
                }
                GeometryReader { geo in
                    let widths = Self.sliceWidths(count: people.count, total: geo.size.width, focus: focus)
                    let focusWidth = widths.max() ?? geo.size.width
                    HStack(spacing: 0) {
                        ForEach(Array(people.enumerated()), id: \.element.id) { index, person in
                            slice(
                                person, focused: index == focus, width: widths[safe: index] ?? 0,
                                height: geo.size.height, faceWidth: focusWidth * 0.6)
                        }
                    }
                }
            }
            .overlay(alignment: .topLeading) {
                if size != .wide {
                    Label(
                        size == .large ? "People over time" : "People", systemImage: SpellLore.emblem(.peopleOverTime)
                    )
                    .labelStyle(SpellKickerLabelStyle())
                    .font(.caption.weight(.bold)).foregroundStyle(.white)
                    .padding(.horizontal, 10).frame(height: 24)
                    .glassCapsule(fill: 0.14, stroke: 0.25)
                    .padding(.leading, 14).padding(.top, 14)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: radiusOverride ?? size.radius, style: .continuous))
        }
        .spellTile(card, of: .peopleOverTime)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("People over time")
        .onAppear { onScreen = true }
        .onChange(of: session.people.lastSeen) {
            guard let id = session.people.lastSeen?.personID else { return }
            // Unseen, while the page is still on its way out: the portrait lands in the wide place.
            if let index = stripPeople.firstIndex(where: { $0.id == id }) { focus = index }
        }
        .onDisappear { onScreen = false }
        // Also when Home comes back, which may be on another day. Asking again on the same day costs nothing.
        .task(id: PortraitsKey(people: people.map(\.id), onScreen: onScreen)) {
            guard onScreen else { return }
            for person in people where !Task.isCancelled { _ = await session.people.portrait(for: person.id) }
        }
        .task(id: SpotlightKey(go: onScreen && !rests && !reduceMotion && scenePhase == .active, count: people.count)) {
            guard onScreen, !rests, !reduceMotion, scenePhase == .active, people.count > 1 else { return }
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(3.2))
                guard !Task.isCancelled else { return }
                withAnimation(.spring(duration: 0.9, bounce: 0.15)) { focus = (focus + 1) % people.count }
            }
        }
    }

    private struct PortraitsKey: Equatable { let people: [String]; let onScreen: Bool }
    private struct SpotlightKey: Equatable { let go: Bool; let count: Int }

    /// The focused slice gets 2.6 shares of the width, the others one each.
    nonisolated static func sliceWidths(count: Int, total: CGFloat, focus: Int) -> [CGFloat] {
        guard count > 0 else { return [] }
        guard count > 1 else { return [total] }
        let share = total / (CGFloat(count - 1) + 2.6)
        return (0..<count).map { $0 == focus % count ? share * 2.6 : share }
    }

    private func slice(_ person: PersonInfo, focused: Bool, width: CGFloat, height: CGFloat, faceWidth: CGFloat)
        -> some View
    {
        let tile = tiles.tile(for: person.id, router: router)
        let _ = describe(tile, person: person, focused: focused)
        return Button {
            router.open(outOf: padHoleObject) {
                SpellCaster.openPeople(person.id, photo: photo(of: person), from: tile, router: router)
            }
        } label: {
            ZStack(alignment: .bottom) {
                Group {
                    if let photo = photo(of: person) {
                        PeoplePortraitImage(
                            photo: photo, personID: person.id, faceWidth: faceWidth,
                            faceLine: PeoplePortraitImage.tileFaceLine, flightAnchor: tile.anchor
                        )
                        .id(photo.id)
                        .transition(.opacity)
                    } else {
                        PeoplePortraitLoading(personID: person.id)
                    }
                }
                .frame(width: width, height: height)
                words(person, focused: focused).allowsHitTesting(false)
            }
            .frame(width: width, height: height)
            .clipped()
            .overlay(alignment: .trailing) { Rectangle().fill(.black.opacity(0.85)).frame(width: 1) }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .spellTile(tile, of: .peopleOverTime, part: person.id)
        .accessibilityLabel(person.displayName)
        .accessibilityHint("Opens People over time on \(person.displayName)")
    }

    private func photo(of person: PersonInfo) -> PersonAsset? { session.people.portraits[person.id]?.photo }

    /// The name under the face that has the spotlight.
    private func words(_ person: PersonInfo, focused: Bool) -> some View {
        ZStack(alignment: .bottom) {
            LinearGradient(colors: [.clear, .black.opacity(0.75)], startPoint: .center, endPoint: .bottom)
            Text(SpellSubtitle.firstName(person.name))
                .font((size == .wide ? Font.caption : .footnote).weight(.heavy))
                .foregroundStyle(.white)
                .lineLimit(1).fixedSize()
                .padding(.bottom, 9)
                .opacity(focused ? 1 : 0)
        }
    }

    /// What the flight to the page and back needs to know about a face.
    private func describe(_ tile: SpellTile, person: PersonInfo, focused: Bool) {
        tile.cover = AnyView(words(person, focused: focused))
        if photo(of: person) == nil { tile.anchor.pose = nil }
    }
}
