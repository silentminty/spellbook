import SwiftUI

extension TableWake {
    /// How an object opens, and how it closes: more slowly, so that it doesn't snap shut behind the light.
    var motion: Animation { isOpen ? .spring(response: 0.38, dampingFraction: 0.78) : .easeInOut(duration: 0.55) }
}

/// Something on the table that turns on and on while its object moves. It stops where it is, and standing
/// still it has no timeline.
struct TableTurning<Content: View>: View {
    let moves: Bool
    /// Draws it after it has turned for that many seconds.
    @ViewBuilder let content: (TimeInterval) -> Content

    /// How long it has turned before, and since when it is turning now.
    @State private var turned: TimeInterval = 0
    @State private var since: Date?

    var body: some View {
        Group {
            if moves, let since {
                TimelineView(.animation(minimumInterval: 1.0 / 30)) { context in
                    content(turned + context.date.timeIntervalSince(since))
                }
                .transition(.identity)
            } else {
                content(turned).transition(.identity)
            }
        }
        .onChange(of: moves, initial: true) {
            if moves {
                since = .now
            } else if let started = since {
                turned += Date.now.timeIntervalSince(started)
                since = nil
            }
        }
    }
}
