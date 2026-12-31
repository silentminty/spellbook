import SwiftUI

/// What syncs through iCloud, and whether it does.
struct SettingsCloudPage: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        @Bindable var sync = app.sync
        VStack(alignment: .leading, spacing: 18) {
            SettingsCaption("Trips, your home location, how Home is arranged and key names.")
            CloudArt(isOn: sync.enabled)
            SettingsSwitch(title: "Keep my devices the same", isOn: $sync.enabled)
            status
            SettingsCaption("Photos are never sent to iCloud.")
        }
    }

    @ViewBuilder private var status: some View {
        switch app.sync.problem {
        case .full:
            SettingsCaption("iCloud storage for SpellBook is full. New changes stay on this device.")
        case .newerVersion:
            SettingsCaption("Another device has a newer SpellBook. Update this one to sync.")
        case nil:
            if let date = app.sync.lastReceived {
                TimelineView(.everyMinute) { _ in
                    SettingsCaption("Last change received \(date.formatted(.relative(presentation: .named)))")
                }
            } else {
                SettingsCaption("Nothing received yet")
            }
        }
    }
}
