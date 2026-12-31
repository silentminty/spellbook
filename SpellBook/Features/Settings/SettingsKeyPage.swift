import SwiftUI

/// What the API key opens.
struct SettingsKeyPage: View {
    let permissions: [String: KeyPermission.Status]
    let checking: Bool
    let checkAgain: () -> Void
    @State private var showsInfo = false

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            if let intro { SettingsCaption(intro) }
            KeyRingView(statuses: permissions)
            HStack(spacing: 12) {
                SettingsButton(checking ? "Checking…" : "Check again", action: checkAgain)
                    .disabled(checking)
                    .opacity(checking ? 0.5 : 1)
                GlassIconButton(systemName: "info", label: "What the permissions are for") { showsInfo = true }
            }
        }
        .sheet(isPresented: $showsInfo) { PermissionInfoSheet(statuses: permissions) }
        .onChange(of: permissions) {
            if let note = SettingsList.missingNote(permissions) {
                AccessibilityNotification.Announcement(note).post()
            }
        }
    }

    /// Nothing while the check runs.
    private var intro: String? {
        if let note = SettingsList.missingNote(permissions) { return note }
        if permissions.isEmpty { return nil }
        if permissions.values.contains(.unknown) {
            return "Couldn't check some permissions. Check your connection and try again."
        }
        return "It opens everything SpellBook does. Tap a key to see what it is for."
    }
}
