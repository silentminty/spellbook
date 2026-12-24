import SwiftUI

/// What Home's two layouts share: the spells' data, the saved arrangement and whether "Arrange spells" is open.
/// Home keeps one, so switching between the layouts doesn't build the data again.
@Observable final class SpellDeck {
    /// Nil until the library has arrived.
    fileprivate(set) var data: SpellDeckData?
    var arranging = false
    fileprivate(set) var arrangement = SpellPreferences().arrangement
    @ObservationIgnored fileprivate var spellToCast: SpellID?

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

    func openArrange() {
        Haptics.tap()
        arranging = true
    }
}

/// Keeps a `SpellDeck` filled and presents "Arrange spells" for it.
struct SpellDeckHost: ViewModifier {
    let deck: SpellDeck
    @Environment(AppModel.self) private var app
    @Environment(Session.self) private var session
    @Environment(Router.self) private var router

    private struct Key: Equatable { let ready: Bool; let revision: Int; let dayKey: Int; let namedPeople: Int; let saved: [SavedTrip]; let removed: Set<String> }

    func body(content: Content) -> some View {
        @Bindable var deck = deck
        content
            .fullScreenCover(isPresented: $deck.arranging, onDismiss: finishArrange) {
                SpellArrangeView(availability: deck.availability(session), onCast: { spell in
                    deck.spellToCast = spell
                    deck.arranging = false
                }, onDone: { deck.arranging = false }, onChange: { session.sync?.changed() })
            }
            .onChange(of: app.syncPreferences.spellRevision, initial: true) {
                if !deck.arranging { deck.arrangement = SpellPreferences().arrangement }
            }
            .task(id: Key(ready: session.library.state == .ready, revision: session.library.revision, dayKey: LocalClock.dayKey(SpellDeckView.today()),
                          namedPeople: session.people.named.count, saved: session.trips.trips, removed: session.actions.removedIDs)) {
                guard session.library.state == .ready else { deck.data = nil; return }
                let assets = session.library.assets
                let named = session.people.named.count
                let trip = session.trips.last
                let removed = session.actions.removedIDs
                let today = SpellDeckView.today()
                let updated = await Task.detached {
                    let visible = removed.isEmpty ? assets : assets.filter { !removed.contains($0.id) }
                    let library = await TripSuggestions.prepare(visible)
                    var story: TripStory.Saved?
                    if let trip { story = await TripStory.build(trip, library: library) }
                    var data = SpellDeckData.build(assets: visible, namedPeopleCount: named, tripStory: story, today: today)
                    if trip == nil {
                        data.suggestionCount = await TripSuggestions.suggestions(in: library).filter { $0.endDay <= LocalClock.dayKey(today) }.count
                    }
                    return data
                }.value
                if !Task.isCancelled { deck.data = updated }
            }
    }

    private func finishArrange() {
        deck.arrangement = SpellPreferences().arrangement
        if let spell = deck.spellToCast, let data = deck.data {
            SpellCaster.cast(spell, data: data, router: router)
        }
        deck.spellToCast = nil
    }
}
