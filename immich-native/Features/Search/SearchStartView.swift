import SwiftUI

/// The bubbles of Search on iPhone: round photos of what you may remember (see `SearchBubbles`). Tapping them builds the
/// search. `none` stands in their place when the library has nothing to make them from.
struct SearchStartView<None: View>: View {
    let model: SearchModel
    /// The space the bubbles have. It doesn't change with the keyboard, so they stay where they are.
    let size: CGSize
    /// The photos cover the lower part of the page: the bubbles move up, and only the likeliest and the selected ones
    /// fit.
    var isCompact = false
    @ViewBuilder let none: () -> None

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
    }

    private var ingredients: Ingredients {
        Ingredients(
            revision: session.library.revision, isLibraryReady: session.library.state == .ready,
            people: session.people.named, recentPeople: session.people.recents.ids, removed: session.actions.removedIDs,
            favorites: session.actions.favoriteOverrides, home: session.library.home, looks: session.search.looks.photos
        )
    }

    var body: some View {
        let bubbles = session.search.bubbles
        Group {
            if let bubbles, !bubbles.isEmpty {
                field(bubbles)
            } else if bubbles != nil, session.library.state == .ready, !isCompact {
                none()
            } else {
                Color.clear.frame(width: size.width, height: size.height)
            }
        }
        .task(id: ingredients) {
            let ingredients = ingredients
            let input = SearchBubbles.Input(
                assets: session.library.assets, removed: ingredients.removed, favorites: ingredients.favorites,
                people: ingredients.people, recentPeople: ingredients.recentPeople, home: ingredients.home,
                looks: ingredients.looks)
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

    private func field(_ bubbles: [SearchBubble]) -> some View {
        let spots = SearchBubbleLayout.place(
            bubbles.map(\.size), keeping: Set(bubbles.indices.filter { model.isSelected(bubbles[$0]) }),
            width: size.width, height: size.height, textScale: min(max(textScale, 1), 1.4))
        let shown = bubbles.enumerated().filter { spots[$0.offset] != nil }
        return ZStack {
            ForEach(shown, id: \.element.id) { index, bubble in
                if let spot = spots[index] {
                    SearchBubbleButton(bubble: bubble, diameter: spot.diameter, isSelected: model.isSelected(bubble)) {
                        Haptics.tap()
                        model.toggle(bubble)
                    }
                    .bob(
                        amplitude: SearchBubbleLayout.drift, period: 3.4 + 0.5 * Double(index % 4),
                        phase: Double(index) * 0.27
                    )
                    .bloom(index: index, step: 0.02)
                    .position(spot.center)
                    .transition(.opacity)
                }
            }
        }
        .frame(width: size.width, height: size.height)
        .animation(reduceMotion ? nil : Motion.spring, value: spots)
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
