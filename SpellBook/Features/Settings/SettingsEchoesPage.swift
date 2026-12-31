import SwiftUI

/// Whether Echoes may use cellular data.
struct SettingsEchoesPage: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        @Bindable var network = app.network
        VStack(alignment: .leading, spacing: 18) {
            SettingsSwitch(title: "Use cellular data", isOn: $network.allowEchoesCellular)
            SettingsCaption("Echoes downloads videos to listen for sounds.")
        }
    }
}
