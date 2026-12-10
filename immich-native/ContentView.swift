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
            case .ready(let session):
                RootView()
                    .environment(session)
                    .id(ObjectIdentifier(session))
                    .transition(.opacity)
            }
        }
        .animation(Motion.fade, value: phaseKey)
    }

    private var phaseKey: Int {
        switch app.phase {
        case .launching: 0
        case .connect: 1
        case .ready: 2
        }
    }
}
