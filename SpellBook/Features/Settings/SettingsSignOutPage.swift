import SwiftUI

/// The question before signing out, or before leaving the sample photos.
struct SettingsSignOutPage: View {
    let stay: () -> Void
    @Environment(Session.self) private var session
    @Environment(AppModel.self) private var app
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            SettingsCaption(
                session.isSample
                    ? "What you changed here is forgotten."
                    : "Your API key leaves this device. Your photos stay where they are, on your server."
            )
            HStack(spacing: 12) {
                GoldButton(session.isSample ? "Leave" : "Sign out") {
                    // Long enough for the book to get back to its place on sign-in's cover.
                    app.signOut(after: .seconds(reduceMotion ? 0.2 : 0.8))
                }
                SettingsButton("Stay", action: stay)
            }
        }
    }
}
