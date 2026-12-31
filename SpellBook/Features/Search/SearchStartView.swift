import SwiftUI

/// The bubbles of Search: round photos of what you may remember (see `SearchBubbles`). Tapping them builds the
/// search. `none` stands in their place when the library has nothing to make them from.
struct SearchStartView<None: View>: View {
    let model: SearchModel
    /// The space the bubbles have. It doesn't change with the keyboard, so they stay where they are.
    let size: CGSize
    /// The photos cover the lower part of the page: the bubbles move up, and only the likeliest and the selected ones
    /// fit.
    var isCompact = false
    @ViewBuilder let none: () -> None

    @Environment(\.searchHovers) private var hovers
    @Environment(\.horizontalSizeClass) private var widthClass
    @Environment(Session.self) private var session
    @Environment(Router.self) private var router
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// How much larger text is than usual.
    @ScaledMetric(relativeTo: .subheadline) private var textScale: CGFloat = 1
    #if DEBUG
        @State private var debugTapped = false
    #endif

    /// What the bubbles are worked out from. They are worked out again when any of it changes.
    private struct Ingredients: Equatable {
        let revision: Int
        let isLibraryReady: Bool
        let people: [PersonInfo]
        let recentPeople: [String]
        let removed: Set<String>
        let favorites: [String: Bool]
        let home: GeoPoint?
        let looks: [String: [SearchBubble.Photo]]
        let habits: SearchHabits.Summary
        /// Another day has other bubbles.
        let day: Int
    }

    private var ingredients: Ingredients {
        Ingredients(
            revision: session.library.revision, isLibraryReady: session.library.state == .ready,
            people: session.people.named, recentPeople: session.people.recents.ids, removed: session.actions.removedIDs,
            favorites: session.actions.favoriteOverrides, home: session.library.home,
            looks: session.search.looks.photos,
            habits: session.search.habits.summary(), day: LocalClock.today()
        )
    }

    /// When the bubbles above the sheet are put in their spots again.
    private struct Arrangement: Equatable {
        let space: SearchBubbleBoard.Space?
        let first: [SearchBubble]?
        let following: [SearchBubble]?
        let selection: SearchFollowUps.Selection?
    }

    /// When what goes with the selection is worked out again.
    private struct Question: Equatable {
        let selection: SearchFollowUps.Selection?
        let first: [SearchBubble]?
        let ingredients: Ingredients
    }

    /// The space of the bubbles above the sheet; nil while there is no sheet.
    private var space: SearchBubbleBoard.Space? {
        isCompact
            ? .init(
                width: size.width, height: size.height, textScale: scale, amount: session.search.amount,
                grow: widthClass == .regular) : nil
    }

    private var scale: CGFloat { min(max(textScale, 1), 1.4) }

    private var input: SearchBubbles.Input {
        SearchBubbles.Input(
            assets: session.library.assets, amount: session.search.amount, removed: session.actions.removedIDs,
            favorites: session.actions.favoriteOverrides, people: session.people.named,
            recentPeople: session.people.recents.ids, home: session.library.home, looks: session.search.looks.photos,
            habits: session.search.habits.summary())
    }

    var body: some View {
        let bubbles = session.search.bubbles
        let following = model.following
        Group {
            if let bubbles, !bubbles.isEmpty {
                field(bubbles)
            } else if bubbles != nil, session.library.state == .ready, !isCompact {
                none()
            } else {
                Color.clear.frame(width: size.width, height: size.height)
            }
        }
        .onChange(
            of: Arrangement(
                space: space, first: bubbles, following: following.bubbles, selection: following.selection),
            initial: true
        ) { arrange() }
        .task(id: Question(selection: model.countable, first: bubbles, ingredients: ingredients)) {
            // While the library loads, nothing is known to have no photos.
            guard let bubbles, session.library.state == .ready else { return }
            let people = session.people
            await following.follow(model.countable, start: input, first: bubbles) {
                try await people.knownTimelineAssets(for: $0, maxAge: 86_400)
            }
        }
        .task(id: ingredients) {
            let input = input
            let made = await Self.make(input)
            guard !Task.isCancelled else { return }
            session.search.bubbles = made
            #if DEBUG
                debugTap(made)
            #endif
        }
        .task {
            session.library.ensureLoaded()
            if session.features.smartSearch { session.search.looks.refresh() }
        }
    }

    @concurrent nonisolated private static func make(_ input: SearchBubbles.Input) async -> [SearchBubble] {
        SearchBubbles.make(input)
    }

    /// Puts the bubbles above the sheet in their spots, or lets go of the spots when the sheet leaves.
    private func arrange() {
        let following = model.following
        guard let space, let first = session.search.bubbles else {
            following.board = nil
            return
        }
        var board = following.board.flatMap { $0.space == space ? $0 : nil } ?? newBoard(first, space)
        board.show(following.bubbles ?? first, removed: session.actions.removedIDs, isSelected: model.isSelected)
        guard board != following.board else { return }
        withAnimation(reduceMotion ? Motion.fade : .spring(duration: 0.4)) { following.board = board }
    }

    private func newBoard(_ first: [SearchBubble], _ space: SearchBubbleBoard.Space) -> SearchBubbleBoard {
        SearchBubbleBoard(first, space: space, isSelected: model.isSelected)
    }

    /// The bubbles that have a spot: at the start all that fit, above the sheet those on the board.
    private func placed(_ first: [SearchBubble]) -> [Placed] {
        if let space {
            let board = model.following.board ?? newBoard(first, space)
            return board.slots.enumerated().compactMap { index, slot in
                slot.bubble.map { bubble in
                    Placed(bubble: bubble, spot: slot.spot, pace: first.firstIndex { $0.id == bubble.id } ?? index)
                }
            }
        }
        let spots = SearchBubbleLayout.place(
            first.map(\.size), width: size.width, height: size.height, textScale: scale, grow: widthClass == .regular)
        return zip(first, spots).enumerated().map { Placed(bubble: $1.0, spot: $1.1, pace: $0) }
    }

    private struct Placed: Identifiable {
        let bubble: SearchBubble
        let spot: SearchBubbleLayout.Spot
        /// Its place in the line, for how it drifts.
        let pace: Int
        var id: String { bubble.id }
    }

    private func field(_ bubbles: [SearchBubble]) -> some View {
        let placed = placed(bubbles)
        return ZStack {
            ForEach(placed) { item in
                let bubble = item.bubble
                SearchBubbleButton(
                    bubble: bubble, diameter: item.spot.diameter, isSelected: model.isSelected(bubble)
                ) {
                    Haptics.tap()
                    model.toggle(bubble)
                }
                .modifier(PointerLift(on: hovers))
                .bob(
                    amplitude: SearchBubbleLayout.drift, period: 3.4 + 0.5 * Double(item.pace % 4),
                    phase: Double(item.pace) * 0.27
                )
                .bloom(index: item.pace, step: 0.02)
                .position(item.spot.center)
                .transition(reduceMotion ? .opacity : .scale(scale: 0.55).combined(with: .opacity))
            }
        }
        .frame(width: size.width, height: size.height)
        .animation(reduceMotion ? nil : Motion.spring, value: placed.map(\.spot.center))
        // Under Reduce Motion they don't travel: the old places fade into the new ones.
        .id(reduceMotion && isCompact)
        .transition(.opacity)
        // Nothing drifts under the Viewer or a page pushed over Search.
        .motionRests(router.searchViewer != nil || !router.searchPath.isEmpty)
    }

    #if DEBUG
        /// Simulator testing: -debugBubbles "maya,summer" taps those bubbles once they are there.
        private func debugTap(_ bubbles: [SearchBubble]) {
            guard !debugTapped, session.library.state == .ready,
                let value = UserDefaults.standard.string(forKey: "debugBubbles")
            else { return }
            debugTapped = true
            for words in value.split(separator: ",") {
                if let bubble = bubbles.first(where: { $0.words == words }), !model.isSelected(bubble) {
                    model.toggle(bubble)
                }
            }
        }
    #endif
}

/// One round photo with its name in it. Selected, it has a ring and glows in the accent color.
private struct SearchBubbleButton: View {
    let bubble: SearchBubble
    let diameter: CGFloat
    let isSelected: Bool
    let action: () -> Void

    @Environment(Session.self) private var session
    @Environment(\.displayScale) private var displayScale

    var body: some View {
        let accent = session.ambient.accent
        Button(action: action) {
            picture
                .frame(width: diameter, height: diameter)
                .overlay(alignment: .bottom) { name }
                .clipShape(Circle())
                .overlay(
                    Circle().strokeBorder(
                        isSelected ? accent : Color.white.opacity(0.28), lineWidth: isSelected ? 3 : 1)
                )
                .shadow(color: isSelected ? accent : .clear, radius: 17)
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .animation(Motion.snappy, value: isSelected)
        .accessibilityLabel(bubble.label)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .accessibilityHint(isSelected ? "Takes it out of the search" : "Adds it to the search")
    }

    @ViewBuilder private var picture: some View {
        if case .person(let id) = bubble.kind {
            PersonAvatar(personId: id, size: diameter)
        } else if let photo = bubble.photo {
            AssetImage(
                id: photo.id, thumbhash: photo.thumbhash, size: .preview, maxPixel: Int(diameter * displayScale),
                progressive: true)
        }
    }

    private var name: some View {
        Text(bubble.label)
            .font(.subheadline.weight(.bold))
            .foregroundStyle(.white)
            .multilineTextAlignment(.center)
            // One long word gets smaller; it isn't split.
            .lineLimit(bubble.label.contains(" ") ? 2 : 1)
            .minimumScaleFactor(0.6)
            .frame(width: diameter * 0.72)
            // High enough for the circle to be as wide as the name.
            .padding(.bottom, diameter * 0.14)
            .frame(width: diameter, height: diameter / 2, alignment: .bottom)
            .background(
                LinearGradient(colors: [.clear, .black.opacity(0.8)], startPoint: .top, endPoint: .bottom))
    }
}

/// Recent searches, offered while the field has the focus and nothing in it.
struct SearchRecents: View {
    let recents: [String]
    let pick: (String) -> Void
    let clear: () -> Void

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(recents, id: \.self) { recent in
                    Button {
                        pick(recent)
                    } label: {
                        Chip(text: recent, systemImage: "clock.arrow.circlepath")
                            .frame(minHeight: Tokens.tapTarget)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Recent search, \(recent)")
                }
                Button("Clear", action: clear)
                    .font(.label).foregroundStyle(Tokens.textSecondary)
                    .frame(minWidth: Tokens.tapTarget, minHeight: Tokens.tapTarget)
                    .accessibilityLabel("Clear recent searches")
            }
        }
    }
}
