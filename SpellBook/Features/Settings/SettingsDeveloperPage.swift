import SwiftUI

/// Tools for working on the app.
struct SettingsDeveloperPage: View {
    let close: () -> Void
    @Environment(Router.self) private var router
    @AppStorage("dev.unlocked") private var devUnlocked = false

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            if !SpellID.shelved.contains(.play) {
                SettingsButton("Echoes sounds") { router.push(.echoesSounds) }
            }
            SettingsButton("Daydream test") { router.push(.daydreamStats) }
            Button("Hide Developer") {
                devUnlocked = false
                close()
            }
            .font(.footnote).foregroundStyle(Tokens.textSecondary).frame(minHeight: Tokens.tapTarget)
        }
    }
}
