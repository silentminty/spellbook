import SwiftUI

struct RootView: View {
    @Environment(Session.self) private var session
    var body: some View {
        ZStack {
            AmbientBackground()
            Text("Connected to \(session.serverName)").foregroundStyle(.white)
        }
    }
}
