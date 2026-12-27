import SwiftUI

/// Where the edit bar and its tray lie over Home: on iPhone at the bottom, within reach of the thumb, with the
/// tray above the bar; on iPad at the top, with the tray below it.
struct HomeEditControls<Bar: View, Tray: View>: View {
    let deck: SpellDeck
    /// The tray of spells that aren't on Home is open.
    let adding: Bool
    /// The stationary table also puts the bar at the bottom.
    var bottom: Bool = Self.atBottom
    private var edge: Alignment { bottom ? .bottom : .top }
    @ViewBuilder let bar: Bar
    @ViewBuilder let tray: Tray

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    static var atBottom: Bool { UIDevice.current.userInterfaceIdiom == .phone }
    static var alignment: Alignment { atBottom ? .bottom : .top }

    var body: some View {
        VStack(spacing: 10) {
            if bottom {
                if adding { shownTray }
                measuredBar.accessibilitySortPriority(1)
            } else {
                bar
                if adding { shownTray }
            }
        }
        // As large as the accessibility sizes go before the bar and the tray would cover the page.
        .dynamicTypeSize(...DynamicTypeSize.accessibility2)
        .padding(.horizontal, 12)
        .padding(bottom ? .bottom : .top, 6)
        .frame(maxWidth: 440)
        .accessibilityElement(children: .contain)
        .transition(
            reduceMotion
                ? .opacity.animation(Motion.fade)
                : .opacity.combined(with: .offset(y: bottom ? 12 : -12)))
    }

    private var shownTray: some View {
        tray
            .frame(maxHeight: 420, alignment: edge)
            .transition(.opacity.animation(Motion.fade))
    }

    /// What is carried scrolls the page just above the bar, not under it.
    private var measuredBar: some View {
        bar
            .onGeometryChange(for: CGFloat.self) {
                $0.size.height
            } action: {
                deck.editBarHeight = $0 + 6
            }
            .onDisappear { deck.editBarHeight = 0 }
    }
}

/// The glass bar on Home while it is edited in place: +, the layout switch, Tidy up and Done.
/// It knows nothing about the layout under it.
struct HomeEditBar: View {
    /// The layouts to switch between. With one, there is no switch.
    let layouts: [SpellLayoutStyle]
    let layout: SpellLayoutStyle
    /// Whether there is something to tidy up. Nil for a layout without Tidy up.
    var canTidy: Bool? = nil
    /// The tray of spells that aren't on Home is open.
    let adding: Bool
    /// For putting VoiceOver on + when editing starts.
    let addFocused: AccessibilityFocusState<Bool>.Binding
    let onAdd: () -> Void
    let onLayout: (SpellLayoutStyle) -> Void
    var onTidy: () -> Void = {}
    let onDone: () -> Void

    @ScaledMetric(relativeTo: .subheadline) private var textSize: CGFloat = 15

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 6) {
                addButton
                Spacer(minLength: 0)
                if layouts.count > 1 { layoutSwitch }
                Spacer(minLength: 0)
                tidyButton
                doneButton
            }
            .padding(6)
            .barGlass(Capsule())

            // Larger text doesn't fit in one line: the layout switch gets its own.
            VStack(spacing: 6) {
                HStack(spacing: 6) {
                    addButton
                    Spacer(minLength: 0)
                    tidyButton
                    doneButton
                }
                if layouts.count > 1 { layoutSwitch }
            }
            .padding(6)
            .barGlass(RoundedRectangle(cornerRadius: 28, style: .continuous))
        }
    }

    private var addButton: some View {
        Button(action: onAdd) {
            Image(systemName: "plus")
                .font(.system(size: 19, weight: .bold))
                .foregroundStyle(.white)
                .rotationEffect(.degrees(adding ? 45 : 0))
                .frame(width: Tokens.tapTarget, height: Tokens.tapTarget)
                .background(.white.opacity(adding ? 0.22 : 0.1), in: Circle())
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(adding ? "Close the spells to add" : "Add a spell")
        .accessibilityFocused(addFocused)
    }

    @ViewBuilder private var tidyButton: some View {
        if let canTidy {
            Button(action: onTidy) {
                label("Tidy up").opacity(canTidy ? 1 : 0.35)
            }
            .buttonStyle(.plain)
            .disabled(!canTidy)
        }
    }

    private var doneButton: some View {
        Button(action: onDone) {
            label("Done", color: Color(hex: 0x1A0D05))
                .background(Tokens.fallbackAccent, in: Capsule())
        }
        .buttonStyle(.plain)
    }

    private var layoutSwitch: some View {
        HStack(spacing: 0) {
            ForEach(layouts, id: \.self) { option in
                let isOn = option == layout
                Button {
                    if !isOn { onLayout(option) }
                } label: {
                    label(option.title)
                        .background { if isOn { Capsule().fill(.white.opacity(0.24)) } }
                }
                .buttonStyle(.plain)
                .accessibilityLabel("\(option.title) layout")
                .accessibilityAddTraits(isOn ? .isSelected : [])
            }
        }
        .background(.white.opacity(0.08), in: Capsule())
    }

    private func label(_ title: String, color: Color = .white) -> some View {
        Text(title)
            .font(.system(size: textSize, weight: .bold))
            .lineLimit(1)
            .minimumScaleFactor(0.7)
            .foregroundStyle(color)
            .padding(.horizontal, 11)
            .frame(minWidth: Tokens.tapTarget, minHeight: Tokens.tapTarget)
            .contentShape(Capsule())
    }
}

/// The quiet Edit control at the end of the phone table or beside the iPad account.
struct TableEditButton: View {
    let start: () -> Void
    var body: some View {
        Button("Edit", action: start)
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(Tokens.textSecondary)
            .padding(.horizontal, 20)
            .frame(minWidth: Tokens.tapTarget, minHeight: Tokens.tapTarget)
            .contentShape(Rectangle())
            .accessibilityHint("Moves and hides spells, or changes the Home layout")
            .accessibilitySortPriority(-100)
    }
}
