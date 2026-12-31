import SwiftUI

/// Root: Connect until a session exists, then the main UI.
struct ContentView: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        ZStack {
            switch app.phase {
            case .launching:
                AmbientBackground()
            case .connect(let prefill, let message):
                ConnectView(model: ConnectModel(prefill: prefill, message: message))
                    .transition(.opacity)
                    .zIndex(1)
            case .ready(let session):
                RootView()
                    .environment(session)
                    .id(ObjectIdentifier(session))
                    .transition(app.isSigningOut ? Self.underSignIn : .opacity)
            }
        }
        .animation(Motion.fade, value: phaseKey)
    }

    /// Signing out, the page stays whole while sign-in fades in over it. Both have the book in the same place, which
    /// would dim if the two crossfaded.
    private static let underSignIn = AnyTransition.asymmetric(
        insertion: .opacity, removal: .opacity.animation(.linear(duration: 0.05).delay(0.3)))

    private var phaseKey: Int {
        switch app.phase {
        case .launching: 0
        case .connect: 1
        case .ready: 2
        }
    }
}
