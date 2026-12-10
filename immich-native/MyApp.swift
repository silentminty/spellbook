import SwiftUI

@main struct ImmichApp: App {
    @State private var app = AppModel()

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environment(app)
                .environment(app.ambient)
                .preferredColorScheme(.dark)
                .tint(app.ambient.accent)
                .task { if case .launching = app.phase { app.start() } }
        }
    }
}
