import SwiftUI

/// What Home's two layouts share: the spells' data, the saved arrangement and whether Home is being edited
/// in place.
/// Home keeps one, so switching between the layouts doesn't build the data again.
@Observable final class SpellDeck {
    /// Nil until the library has arrived.
    fileprivate(set) var data: SpellDeckData?
    /// Goes up each time `data` is built again.
    fileprivate(set) var builds = 0
    /// Home is being edited in place. What syncing brings meanwhile shows when it ends.
    var editing = false
    /// How much of the page's end the edit bar covers. 0 without one there.
    @ObservationIgnored var editBarHeight: CGFloat = 0
    var isPad: Bool { preferences.isPad }
    fileprivate let preferences: SpellPreferences
    fileprivate(set) var arrangement: SpellPreferences.Arrangement

    init(preferences: SpellPreferences = SpellPreferences(isPad: UIDevice.current.userInterfaceIdiom == .pad)) {
        self.preferences = preferences
        arrangement = preferences.arrangement
    }

    /// What `data` was built from.
    @ObservationIgnored fileprivate var source: Source?

    fileprivate struct Source: Equatable {
        let revision: Int
        let dayKey: Int
        let namedPeople: Int
        let saved: [SavedTrip]
        let removed: Set<String>
        let favorites: [String: Bool]
    }

    /// What each spell can show: the library's answer, with the stores that know better laid over it.
    /// Empty until the data is there.
    func availability(_ session: Session) -> [SpellID: SpellAvailability] {
        guard var availability = data?.availability else { return [:] }
        availability[.play] = session.echoes.spellAvailability
        // Hearts given or taken away in the app count at once; until the store has sorted the library, Home's own count stands.
        if let byHeart = session.byHeart.spellAvailability { availability[.silver] = byHeart }
        if let daydream = session.daydream.spellAvailability { availability[.impossibleDay] = daydream }
        if let atlas = session.atlas.spellAvailability { availability[.passport] = atlas }
        if let wideWorld = session.wideWorld.spellAvailability { availability[.wideWorld] = wideWorld }
        return availability
    }

    /// Editing starts once the spells are there.
    func startEditing() {
        guard !editing, data != nil else { return }
        Haptics.tap()
        editing = true
    }

    func endEditing() {
        editing = false
    }

    // MARK: Changes made on Home itself (saved at once)

    func hide(_ spell: SpellID) {
        preferences.setHidden(spell, true)
        show { $0.hidden.insert(spell) }
    }

    func putBack(_ spell: SpellID) {
        preferences.putBack(spell)
        show { $0.putBack(spell) }
    }

    /// Shows a hidden spell again without giving it another place in the order, which syncs.
    func unhide(_ spell: SpellID) {
        preferences.setHidden(spell, false)
        show { $0.hidden.remove(spell) }
    }

    func reorder(_ order: [SpellID]) {
        preferences.setOrder(order)
        show { $0.order = order }
    }

    func setSize(_ size: SpellTileSize, of spell: SpellID) {
        preferences.setSize(size, of: spell)
        show { $0.sizes[spell] = size }
    }

    func setLayout(_ layout: SpellLayoutStyle, session: Session) {
        preferences.setLayoutStyle(layout)
        show { $0.layout = layout }
        if !preferences.isPad { session.sync?.changed() }
    }

    /// While editing, only the change just made shows; otherwise everything that is saved.
    private func show(_ change: (inout SpellPreferences.Arrangement) -> Void) {
        if editing { change(&arrangement) } else { arrangement = preferences.arrangement }
    }
}

/// Keeps a `SpellDeck` filled.
struct SpellDeckHost: ViewModifier {
    let deck: SpellDeck
    @Environment(AppModel.self) private var app
    @Environment(Session.self) private var session
    @Environment(\.scenePhase) private var scenePhase

    private struct PortraitKey: Equatable { let build: Int; let favorites: [String: Bool] }
    /// `favorites` are the hearts when the app last went to the background: only then do they build everything again.
    private struct Key: Equatable {
        let ready: Bool; let revision: Int; let dayKey: Int; let namedPeople: Int; let saved: [SavedTrip];
        let removed: Set<String>; let favorites: [String: Bool]
    }
    @State private var settledFavorites: [String: Bool] = [:]

    func body(content: Content) -> some View {
        // Another day may have begun when the app comes back, so the day is read again then.
        _ = scenePhase
        return
            content
            .onChange(of: app.syncPreferences.spellRevision, initial: true) {
                if !deck.editing { deck.arrangement = deck.preferences.arrangement }
            }
            .onChange(of: deck.editing) {
                if !deck.editing { deck.arrangement = deck.preferences.arrangement }
            }
            .onChange(of: deck.arrangement.hidden.contains(.wideWorld), initial: true) { _, isHidden in
                session.wideWorld.setOnHome(!isHidden)
            }
            .onChange(of: scenePhase) {
                if scenePhase == .background { settledFavorites = session.actions.favoriteOverrides }
            }
            .task(
                id: Key(
                    ready: session.library.state == .ready, revision: session.library.revision,
                    dayKey: LocalClock.dayKey(SpellDeckView.today()),
                    namedPeople: session.people.named.count, saved: session.trips.trips,
                    removed: session.actions.removedIDs,
                    favorites: settledFavorites)
            ) {
                guard session.library.state == .ready else {
                    deck.data = nil
                    deck.source = nil
                    return
                }
                let assets = session.library.assets
                let named = session.people.named.count
                let trip = session.trips.last
                let removed = session.actions.removedIDs
                let favorites = session.actions.favoriteOverrides
                let today = SpellDeckView.today()
                let source = SpellDeck.Source(
                    revision: session.library.revision, dayKey: LocalClock.dayKey(today), namedPeople: named,
                    saved: session.trips.trips, removed: removed, favorites: favorites)
                guard deck.source != source else { return }
                let updated = await Task.detached {
                    let visible = LibraryOrder.applying(removed: removed, favorites: favorites, to: assets)
                    let library = await TripSuggestions.prepare(visible)
                    var story: TripStory.Saved?
                    if let trip { story = await TripStory.build(trip, library: library) }
                    var data = SpellDeckData.build(
                        assets: visible, namedPeopleCount: named, tripStory: story,
                        favorites: favorites, today: today)
                    if trip == nil {
                        data.suggestionCount = await TripSuggestions.suggestions(in: library).filter {
                            $0.endDay <= LocalClock.dayKey(today)
                        }.count
                    }
                    return data
                }.value
                guard !Task.isCancelled else { return }
                deck.data = updated
                deck.source = source
                deck.builds += 1
            }
            // A heart can change today's portrait at once, without building everything again.
            .task(id: PortraitKey(build: deck.builds, favorites: session.actions.favoriteOverrides)) {
                let build = deck.builds, favorites = session.actions.favoriteOverrides
                guard let data = deck.data, data.portraitFavorites != favorites else { return }
                let portrait = await Self.portrait(
                    in: data.liveAssets, favorites: favorites, today: SpellDeckView.today())
                guard !Task.isCancelled, deck.builds == build else { return }
                deck.data?.portrait = portrait
                deck.data?.portraitFavorites = favorites
            }
    }

    @concurrent nonisolated private static func portrait(in photos: [Asset], favorites: [String: Bool], today: Date)
        async -> Asset?
    {
        LivePortraits.todaysPortrait(liveAssets: photos, favorites: favorites, today: today)
    }
}
