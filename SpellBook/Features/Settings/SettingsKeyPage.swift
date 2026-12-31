import SwiftUI

/// What the API key opens.
struct SettingsKeyPage: View {
    let permissions: [String: KeyPermission.Status]
    let checking: Bool
    let checkAgain: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            PermissionList(statuses: permissions)
            if let note = SettingsList.missingNote(permissions) {
                SettingsCaption(note)
            } else if permissions.values.contains(.unknown) {
                SettingsCaption("Couldn't check some permissions. Check your connection and try again.")
            }
            SettingsButton(checking ? "Checking…" : "Check again", action: checkAgain)
                .disabled(checking)
                .opacity(checking ? 0.5 : 1)
        }
        .onChange(of: permissions) {
            if let note = SettingsList.missingNote(permissions) {
                AccessibilityNotification.Announcement(note).post()
            }
        }
    }
}
