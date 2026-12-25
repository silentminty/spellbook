import SwiftUI

/// The API-key permissions the app uses, grouped by what each unlocks
/// (`KeyPermission.grouped()`). With a check result, each id is green (the key
/// has it) or red (missing); without one, ids are plain. Used on Connect and in
/// Settings.
struct PermissionList: View {
    var statuses: [String: KeyPermission.Status] = [:]

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            ForEach(KeyPermission.grouped(), id: \.feature) { group in
                group.ids.enumerated().reduce(Text(group.feature + "  ").foregroundStyle(Tokens.textSecondary)) {
                    line, item in
                    let id = Text(item.element).font(.footnote.monospaced()).foregroundStyle(color(item.element))
                    return line + (item.offset == 0 ? id : Text(", ").foregroundStyle(Tokens.textSecondary) + id)
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(group.feature + ": " + group.ids.map { "\($0)\(word($0))" }.joined(separator: ", "))
            }
        }
        .font(.footnote)
        .textSelection(.enabled)
        .fixedSize(horizontal: false, vertical: true)
    }

    private func color(_ id: String) -> Color {
        switch statuses[id] {
        case .granted: Color(hex: 0x30D158)
        case .missing: Color(hex: 0xFF6961)
        default: .white.opacity(0.85)
        }
    }

    /// VoiceOver: color alone doesn't say granted or missing.
    private func word(_ id: String) -> String {
        switch statuses[id] {
        case .granted: " granted"
        case .missing: " missing"
        default: ""
        }
    }
}
