import SwiftUI

/// What Home shows and does while the Bento is edited in place: the edit bar with its tray of spells
/// to add, and the ways editing ends. Spec: `docs/spells/home-bento-arrange.md`.
struct SpellEditChrome: ViewModifier {
    let deck: SpellDeck
    /// Whether there is something to tidy up, in a layout with Tidy up. Nil for the others.
    var canTidy: Bool? = nil
    var onTidy: () -> Void = {}
    /// How a layout puts a hidden spell back. Nil for after all the others.
    var putBack: ((SpellID) -> Void)? = nil
    @Environment(Session.self) private var session
    @Environment(Router.self) private var router
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase
    /// The tray of spells that aren't on Home is open.
    @State private var adding = false
    /// Where VoiceOver is put when editing starts.
    @AccessibilityFocusState private var addFocused: Bool

    /// Home is the page in front.
    private var atHome: Bool {
        router.section == .home && (router.paths[.home] ?? []).isEmpty && router.viewer == nil && !router.showSearch
    }

    func body(content: Content) -> some View {
        content
            .overlay(alignment: HomeEditControls<EmptyView, EmptyView>.alignment) { if deck.editing { controls } }
            .animation(reduceMotion ? Motion.fade : Motion.snappy, value: deck.editing)
            .animation(reduceMotion ? Motion.fade : Motion.snappy, value: adding)
            // VoiceOver's two-finger scrub ends editing.
            .accessibilityAction(.escape) { deck.endEditing() }
            .onChange(of: deck.editing) {
                adding = false
                router.arrangingHome = deck.editing
                guard deck.editing else { return }
                Task {
                    // Once the bar is there.
                    try? await Task.sleep(for: .milliseconds(500))
                    if deck.editing { addFocused = true }
                }
            }
            // Editing ends when Home is left or the app goes to the background.
            .onChange(of: atHome) { if !atHome { deck.endEditing() } }
            .onChange(of: scenePhase) { if scenePhase == .background { deck.endEditing() } }
            .onDisappear {
                deck.endEditing()
                router.arrangingHome = false
            }
    }

    private var controls: some View {
        HomeEditControls(deck: deck, adding: adding) {
            HomeEditBar(
                layouts: SpellLayoutStyle.choices(isPad: deck.isPad),
                layout: .bento, canTidy: canTidy, adding: adding, addFocused: $addFocused
            ) {
                adding.toggle()
            } onLayout: { layout in
                Haptics.tick()
                deck.endEditing()
                deck.setLayout(layout, session: session)
            } onTidy: {
                onTidy()
            } onDone: {
                deck.endEditing()
            }
        } tray: {
            SpellTray(items: deck.arrangement.tray(availability: deck.availability(session))) { spell in
                Haptics.tick()
                withAnimation(reduceMotion ? Motion.fade : Motion.spring) {
                    if let putBack { putBack(spell) } else { deck.putBack(spell) }
                }
                session.sync?.changed()
            }
        }
    }
}

/// The glass minus at a tile's top leading corner while Home is edited.
struct SpellHideButton: View {
    /// How far its touch area reaches past the tile's corner.
    static let outset: CGFloat = 8

    /// Whether `point` is on the minus of a tile at `frame`.
    static func covers(_ point: CGPoint, on frame: CGRect) -> Bool {
        CGRect(x: frame.minX - outset, y: frame.minY - outset, width: Tokens.tapTarget, height: Tokens.tapTarget)
            .contains(point)
    }

    let spell: SpellID
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: "minus")
                .font(.system(size: 15, weight: .heavy))
                .foregroundStyle(.white)
                .frame(width: 28, height: 28)
                .liquidGlass(in: Circle())
                .frame(width: Tokens.tapTarget, height: Tokens.tapTarget)
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .offset(x: -Self.outset, y: -Self.outset)
        .accessibilityLabel("Hide \(spell.title)")
    }
}

/// An empty spot on Home while it is edited: a tap on it ends that.
struct SpellEditEnd: View {
    let deck: SpellDeck

    var body: some View {
        if deck.editing {
            Color.clear
                .contentShape(Rectangle())
                .onTapGesture { deck.endEditing() }
                .accessibilityHidden(true)
        }
    }
}
