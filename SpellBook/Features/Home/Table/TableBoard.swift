import SwiftUI

/// The scrolling board. It owns the scroll position and when to come to rest.
struct TableBoard<Content: View>: View {
    let objects: Set<TableObject>
    let moves: TableMoves
    let textGrowth: CGFloat
    let editing: Bool
    let lifted: TableObject?
    let ready: Bool
    let light: TableLight
    let loadPlaces: () -> Void
    @ViewBuilder let content: (SpellTable.Layout, CGSize) -> Content

    @Environment(AppModel.self) private var app
    @Environment(\.verticalSizeClass) private var verticalSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var scrolled = ScrollMemory()
    /// The object that is about to open, or whose name is about to come in.
    @State private var waking: (object: TableObject, task: Task<Void, Never>)?

    var body: some View {
        GeometryReader { geometry in
            let width = geometry.size.width, viewport = geometry.size.height
            // On its side the screen is short: the table gets narrower, so the pile and its name fit.
            let limit =
                verticalSize == .compact
                ? SpellTable.width(fitting: viewport, nameRoom: 40 * textGrowth) : SpellTable.maxWidth
            let layout = SpellTable.layout(
                objects, width: width, limit: limit, moves: moves,
                nameRoom: 8 + 44 * textGrowth)
            let turns = layout.turns(viewport: viewport)
            let height = viewport + turns.range
            ScrollView {
                content(layout, CGSize(width: width, height: height))
            }
            .scrollIndicators(.hidden)
            #if DEBUG
                .modifier(DebugScroll(key: "debugTableScroll", ready: ready))
            #endif
            .scrollTargetBehavior(TableRest(turns: turns, scrolled: scrolled, locks: !editing && lifted == nil))
            .onScrollPhaseChange { [scrolled] _, phase in
                scrolled.scrolling = phase != .idle
                if phase == .interacting { scrolled.start = scrolled.offset }
                if phase == .idle || phase == .interacting { scrolled.landing = nil }
                if phase == .idle { settle(turns) }
            }
            .onScrollGeometryChange(for: CGFloat.self) { scroll in
                scroll.contentOffset.y + scroll.contentInsets.top
            } action: { [scrolled] _, offset in
                scrolled.offset = offset
                scroll(turns)
            }
            // Objects can arrive, leave or move while the table stands still.
            .onChange(of: turns, initial: true) { relight(turns) }
            // Something was put down, maybe after the table scrolled along.
            .onChange(of: lifted) {
                guard lifted == nil else { return }
                relight(turns)
                loadPlaces()
            }
        }
        // Places that were moved on another device. While something is carried or edited they wait.
        .onChange(of: app.syncPreferences.spellRevision) { loadPlaces() }
        .ignoresSafeArea(.container, edges: .horizontal)
    }

    /// The table moved under the lamp. The light waits while something is carried, so scrolling along changes
    /// nothing else.
    private func scroll(_ turns: SpellTable.Turns) {
        guard lifted == nil else { return }
        light.lamp.shine(turns, at: scrolled.offset)
        if let object = turns.object(at: scrolled.offset, keeping: light.lit), object != light.lit {
            if scrolled.scrolling, !editing { Haptics.tick() }
            light.lit = object
        }
        if let object = waking?.object ?? light.awake,
            object != light.lit || turns.light(on: object, at: scrolled.offset) < SpellTable.sleepsBelow
        {
            sleep()
        }
        // The last few points take the table a while, and by then it looks still.
        if let landing = scrolled.landing, abs(landing - scrolled.offset) < 4 { settle(turns) }
    }

    /// The table rests: whatever has the light wakes, first the object and then its name.
    private func settle(_ turns: SpellTable.Turns) {
        guard lifted == nil, let object = turns.object(at: scrolled.offset) else { return }
        light.lit = object
        guard waking?.object != object, light.awake != object || light.named != object else { return }
        if light.awake != object { sleep() }
        waking = (
            object,
            Task {
                if light.awake != object {
                    try? await Task.sleep(for: .milliseconds(50))
                    guard !Task.isCancelled else { return }
                    light.awake = object
                }
                try? await Task.sleep(for: .milliseconds(100))
                guard !Task.isCancelled else { return }
                light.named = object
                waking = nil
            }
        )
    }

    private func sleep() {
        waking?.task.cancel()
        waking = nil
        light.awake = nil
        light.named = nil
    }

    /// The table itself changed: the lamp goes to where it belongs now.
    private func relight(_ turns: SpellTable.Turns) {
        guard lifted == nil else { return }
        withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.5)) { light.lamp.shine(turns, at: scrolled.offset) }
        if !scrolled.scrolling { settle(turns) }
    }

}

/// Kept outside SwiftUI's state: it changes on every frame and nothing is drawn from it.
private final class ScrollMemory {
    var offset: CGFloat = 0
    /// A finger scrolls the table, or it still moves from that.
    var scrolling = false
    /// Where the finger took the table.
    var start: CGFloat = 0
    /// Where the table will rest, from letting go until it lies still.
    var landing: CGFloat?
}

/// Lets go of the table with one object under the lamp (`SpellTable.Turns.rest`).
private struct TableRest: ScrollTargetBehavior {
    let turns: SpellTable.Turns
    let scrolled: ScrollMemory
    /// False while something is carried or the table is edited: then it scrolls freely.
    let locks: Bool

    func updateTarget(_ target: inout ScrollTarget, context: TargetContext) {
        guard locks else { return }
        guard scrolled.scrolling else {
            // The table or the screen changed, as when the phone is turned: something stays under the lamp.
            target.rect.origin.y = turns.rest(from: target.rect.minY, letGoAt: target.rect.minY, velocity: 0)
            target.anchor = .top
            return
        }
        let offset = turns.rest(from: scrolled.start, letGoAt: scrolled.offset, velocity: context.velocity.dy)
        target.rect.origin.y = offset
        target.anchor = .top
        scrolled.landing = offset
    }
}

#if DEBUG
    /// Simulator testing: `-debugTableScroll 900` scrolls the table that far once the spells are on it, and
    /// `-debugHomeScroll 900` does the same with Home as the Bento.
    struct DebugScroll: ViewModifier {
        let key: String
        let ready: Bool
        @State private var position = ScrollPosition()

        func body(content: Content) -> some View {
            let offset = UserDefaults.standard.double(forKey: key)
            if offset > 0 {
                content
                    .scrollPosition($position)
                    .task(id: ready) {
                        guard ready else { return }
                        try? await Task.sleep(for: .seconds(2))
                        position.scrollTo(y: offset)
                    }
            } else {
                content
            }
        }
    }
#endif
