import SwiftUI

/// Home as one dark table seen from above: today's pile of prints, the box of all photos and an object
/// for each spell. Spec: `docs/spells/home-table.md`.
///
/// This view gathers what lies on the table; `TableBoard` scrolls it. Scrolling only moves the lamp and the
/// brightness of the objects near it (`TableLamp`). It reaches the board when another object gets the light.
struct TableHomeView: View {
    let deck: SpellDeck
    let stationary: Bool
    @Environment(Session.self) private var session
    @Environment(\.scenePhase) private var scenePhase
    /// The time Daydream's photo is picked for. It moves on only while the pocket watch asks.
    @State private var now = Date()

    var body: some View {
        if stationary {
            GeometryReader { window in
                let inset = window.safeAreaInsets
                let safe = CGRect(origin: CGPoint(x: inset.leading, y: inset.top), size: window.size)
                let size = CGSize(width: safe.maxX + inset.trailing, height: safe.maxY + inset.bottom)
                table(PadTable(size: size, safe: safe))
                    .frame(width: safe.width, height: safe.height, alignment: .topLeading)
                    .offset(x: -safe.minX, y: -safe.minY)
            }
        } else {
            table(nil)
        }
    }

    private func table(_ pad: PadTable?) -> some View {
        let data = HomeData(session.timeline)
        let total = session.timeline.buckets.reduce(0) { $0 + $1.count }
        let bucketYears = session.timeline.buckets.lazy.filter { $0.count > 0 }.map(\.year)
        let years: ClosedRange<Int>? = bucketYears.min().flatMap { oldest in bucketYears.max().map { oldest...$0 } }
        let availability = deck.availability(session)
        // Spells wait for the library; the pile and the box only need the timeline.
        let spells = deck.data == nil ? [] : deck.arrangement.visible { availability[$0]?.isAvailable == true }
        let objects = Set([.today] + (total > 0 ? [.allPhotos] : []) + spells.map(TableObject.spell))
        let lead = data.lead.first
        // Until the library is there, the box holds what the newest months have.
        let covers =
            deck.data?.boxCovers ?? SpellTable.boxCovers(session.timeline.buckets.prefix(2).flatMap { $0.assets ?? [] })

        return TableScene(
            pad: pad,
            deck: deck, objects: objects, data: data, total: total, covers: covers,
            subjects: TableSubjects(session: session, data: deck.data, years: years, now: now),
            now: now, tick: tick
        )
        .toolbar(.hidden, for: .navigationBar)
        .onChange(of: lead?.id, initial: true) {
            if let lead { session.ambient.focus(thumbhash: lead.thumbhash, key: "home-\(lead.id)") }
        }
        .onChange(of: scenePhase) { if scenePhase == .active { tick() } }
    }

    /// Only the minute is read from it, so the same minute changes nothing.
    private func tick() {
        let date = Date()
        if !Calendar.current.isDate(date, equalTo: now, toGranularity: .minute) { now = date }
    }
}

/// The boards share the objects, editing and accessibility. Only the scrolling board
/// changes its stacking order while the light is in transit.
@Observable final class TableLight {
    /// The object that has the light, also while the table scrolls.
    var lit = TableObject.today
    /// The object that is open. Nil while the table scrolls from one to the next.
    var awake: TableObject? = .today
    /// The object whose name shows. It comes in after the object has opened.
    var named: TableObject? = .today
    let lamp = TableLamp()
}
