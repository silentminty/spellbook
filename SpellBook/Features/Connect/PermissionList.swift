import SwiftUI

/// The API-key permissions the app uses, in the order and under the headings of Immich's own list, each with what it is
/// for. With a check result, each has a green check mark (the key has it) or a red cross (missing). Used on Connect and
/// in Settings.
struct PermissionList: View {
    var statuses: [String: KeyPermission.Status] = [:]

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            ForEach(KeyPermission.grouped, id: \.group) { group in
                VStack(alignment: .leading, spacing: 10) {
                    Text(group.group).font(.subheadline.monospaced().weight(.bold)).foregroundStyle(.white)
                        .accessibilityAddTraits(.isHeader)
                    ForEach(group.permissions) { row($0) }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func row(_ permission: KeyPermission) -> some View {
        let status = statuses[permission.id]
        return HStack(alignment: .firstTextBaseline, spacing: 10) {
            Image(systemName: icon(status)).font(.footnote).foregroundStyle(color(status)).frame(width: 18)
            VStack(alignment: .leading, spacing: 2) {
                ViewThatFits(in: .horizontal) {
                    HStack(alignment: .firstTextBaseline, spacing: 8) { name(permission, status) }
                    VStack(alignment: .leading, spacing: 2) { name(permission, status) }
                }
                Text(permission.use).font(.footnote).foregroundStyle(Tokens.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(
            permission.id + word(status) + (permission.required ? ". Required. " : ". ") + permission.use)
    }

    @ViewBuilder private func name(_ permission: KeyPermission, _ status: KeyPermission.Status?) -> some View {
        Text(permission.id).font(.footnote.monospaced())
            .foregroundStyle(status == .missing ? color(status) : .white.opacity(0.9))
            .textSelection(.enabled)
        if permission.required {
            Text("Required").font(.caption2.weight(.semibold)).foregroundStyle(Tokens.textSecondary)
        }
    }

    private func icon(_ status: KeyPermission.Status?) -> String {
        switch status {
        case .granted: "checkmark.circle.fill"
        case .missing: "xmark.circle.fill"
        case .unknown: "questionmark.circle"
        case nil: "circle"
        }
    }

    private func color(_ status: KeyPermission.Status?) -> Color {
        switch status {
        case .granted: Color(hex: 0x30D158)
        case .missing: Color(hex: 0xFF6961)
        default: Tokens.textTertiary
        }
    }

    /// VoiceOver: the icon alone doesn't say granted or missing.
    private func word(_ status: KeyPermission.Status?) -> String {
        switch status {
        case .granted: " granted"
        case .missing: " missing"
        default: ""
        }
    }
}
