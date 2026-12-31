import SwiftUI

/// The question before signing out, or before leaving the sample photos.
struct SettingsSignOutPage: View {
    let stay: () -> Void
    @Environment(Session.self) private var session
    @Environment(AppModel.self) private var app

    var body: some View {
        VStack(spacing: 18) {
            Text(
                session.isSample
                    ? "What you changed here is forgotten."
                    : "Your API key leaves this device. Your photos stay where they are, on your server."
            )
            .font(.title3).foregroundStyle(Tokens.textSecondary)
            .multilineTextAlignment(.center)
            .fixedSize(horizontal: false, vertical: true)
            GoldButton(session.isSample ? "Leave" : "Sign out") { app.signOut() }
            GoldButton("Stay", outlined: true, action: stay)
        }
    }
}
