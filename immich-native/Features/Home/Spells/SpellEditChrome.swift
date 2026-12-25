import SwiftUI

/// What Home shows and does while the Bento is edited in place: the edit bar at the top with its tray of
/// spells to add, and the ways editing ends. Spec: `docs/spells/home-bento-arrange.md`.
struct SpellEditChrome: ViewModifier {
    let deck: SpellDeck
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
            .overlay(alignment: .top) { if deck.editing { controls } }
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
        VStack(spacing: 10) {
            HomeEditBar(layouts: SpellLayoutStyle.available(isPhone: UIDevice.current.userInterfaceIdiom == .phone),
                        layout: .bento, adding: adding, addFocused: $addFocused) {
                adding.toggle()
            } onLayout: { layout in
                Haptics.tick()
                deck.endEditing()
                deck.setLayout(layout)
                session.sync?.changed()
            } onDone: {
                deck.endEditing()
            }
            if adding {
                SpellTray(items: deck.arrangement.tray(availability: deck.availability(session))) { spell in
                    Haptics.tick()
                    withAnimation(reduceMotion ? Motion.fade : Motion.spring) { deck.putBack(spell) }
                    session.sync?.changed()
                }
                .transition(.opacity.animation(Motion.fade))
            }
        }
        // As large as the accessibility sizes go before the bar and the tray would cover the page.
        .dynamicTypeSize(...DynamicTypeSize.accessibility2)
        .padding(.horizontal, 12)
        .padding(.top, 6)
        .frame(maxWidth: 440)
        .transition(reduceMotion ? .opacity.animation(Motion.fade) : .opacity.combined(with: .offset(y: -12)))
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
