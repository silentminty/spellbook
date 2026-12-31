import SwiftUI

/// Whether pages open out of their tile.
struct SettingsMotionPage: View {
    @AppStorage(TileMotion.key) private var tileMotion = true

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            SettingsCaption(
                UIDevice.current.userInterfaceIdiom == .pad
                    ? "Pages open out of their tile or charm. When off, pages open the usual way."
                    : "Photos travel between Home and the page they open. When off, pages open the usual way.")
            GrowingTile(isOn: tileMotion)
            SettingsSwitch(title: "Open tiles with animation", isOn: $tileMotion)
        }
    }
}
