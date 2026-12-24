import SwiftUI

/// The glass bar at the top of Home while it is edited in place: +, the layout switch, Tidy up and Done.
/// It knows nothing about the layout under it.
struct HomeEditBar: View {
    /// The layouts to switch between. With one, there is no switch.
    let layouts: [SpellLayoutStyle]
    let layout: SpellLayoutStyle
    /// Whether there is something to tidy up. Nil for a layout without Tidy up.
    var canTidy: Bool? = nil
    /// The tray of spells that aren't on Home is open.
    let adding: Bool
    let onAdd: () -> Void
    let onLayout: (SpellLayoutStyle) -> Void
    var onTidy: () -> Void = {}
    let onDone: () -> Void

    var body: some View {
        HStack(spacing: 6) {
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

            Spacer(minLength: 0)

            if layouts.count > 1 { layoutSwitch }

            Spacer(minLength: 0)

            if let canTidy {
                Button(action: onTidy) {
                    label("Tidy up").opacity(canTidy ? 1 : 0.35)
                }
                .buttonStyle(.plain)
                .disabled(!canTidy)
            }

            Button(action: onDone) {
                label("Done", color: Color(hex: 0x1A0D05))
                    .background(Tokens.fallbackAccent, in: Capsule())
            }
            .buttonStyle(.plain)
        }
        .padding(6)
        .liquidGlass(in: Capsule(), interactive: false)
    }

    private var layoutSwitch: some View {
        HStack(spacing: 0) {
            ForEach(layouts, id: \.self) { option in
                let isOn = option == layout
                Button { if !isOn { onLayout(option) } } label: {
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
            .font(.system(size: 15, weight: .bold))
            .lineLimit(1)
            .minimumScaleFactor(0.7)
            .foregroundStyle(color)
            .padding(.horizontal, 11)
            .frame(minWidth: Tokens.tapTarget, minHeight: Tokens.tapTarget)
            .contentShape(Capsule())
    }
}
