import SwiftUI

/// The API-key permissions the app uses, in the order and under the headings of Immich's own list, each with what it is
/// for. With a check result, each has a green check mark (the key has it) or a red cross (missing). Opened
/// with the info button of `CompactPermissionList`.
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
            Image(systemName: status.permissionIcon).font(.footnote).foregroundStyle(status.permissionColor).frame(
                width: 18)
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
            permission.id + status.permissionWord + (permission.required ? ". Required. " : ". ") + permission.use)
    }

    @ViewBuilder private func name(_ permission: KeyPermission, _ status: KeyPermission.Status?) -> some View {
        Text(permission.id).font(.footnote.monospaced())
            .foregroundStyle(status == .missing ? status.permissionColor : .white.opacity(0.9))
            .textSelection(.enabled)
        if permission.required {
            Text("Required").font(.caption2.weight(.semibold)).foregroundStyle(Tokens.textSecondary)
        }
    }
}

/// The same list in short, one line for each of Immich's headings: "asset  read, update, delete". Used on Connect and in
/// Settings. The info button tells what each is for.
struct CompactPermissionList: View {
    let intro: String
    var statuses: [String: KeyPermission.Status] = [:]
    @Environment(AppModel.self) private var app
    @State private var showsInfo = false

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 4) {
                Text(intro).font(.footnote).foregroundStyle(Tokens.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
                Button {
                    showsInfo = true
                } label: {
                    Image(systemName: "info.circle").font(.body.weight(.semibold))
                        .frame(width: Tokens.tapTarget, height: Tokens.tapTarget).contentShape(Rectangle())
                }
                .buttonStyle(.plain).foregroundStyle(app.ambient.accent)
                .accessibilityLabel("What the permissions are for")
            }
            list
        }
        .sheet(isPresented: $showsInfo) { PermissionInfoSheet(statuses: statuses) }
    }

    private var list: some View {
        Grid(alignment: .leadingFirstTextBaseline, horizontalSpacing: 14, verticalSpacing: 8) {
            ForEach(KeyPermission.grouped, id: \.group) { group in
                SwiftUI.GridRow {
                    Text(group.group).fontWeight(.bold).foregroundStyle(.white)
                    names(group.permissions).fixedSize(horizontal: false, vertical: true)
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(
                    group.permissions.map { $0.id + statuses[$0.id].permissionWord }.joined(separator: ", "))
            }
        }
        .font(.footnote.monospaced())
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func names(_ permissions: [KeyPermission]) -> Text {
        permissions.enumerated().reduce(Text("")) { line, item in
            let status = statuses[item.element.id]
            let name = Text(item.element.name)
                .foregroundStyle(status == .missing ? status.permissionColor : .white.opacity(0.85))
            let separator = Text(item.offset == 0 ? "" : "  ")
            guard status != nil else {
                let comma = Text(item.offset == 0 ? "" : ", ").foregroundStyle(Tokens.textSecondary)
                return Text("\(line)\(comma)\(name)")
            }
            // A no-break space keeps the mark with its name.
            let mark = Text(Image(systemName: status.permissionIcon)).foregroundStyle(status.permissionColor)
            return Text("\(line)\(separator)\(mark)\u{00A0}\(name)")
        }
    }
}

/// What each permission is for.
private struct PermissionInfoSheet: View {
    let statuses: [String: KeyPermission.Status]
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                HStack {
                    Text("What they're for").font(.title2.weight(.bold)).foregroundStyle(.white)
                        .accessibilityAddTraits(.isHeader)
                    Spacer()
                    GlassIconButton(systemName: "xmark", label: "Close") { dismiss() }
                }
                PermissionList(statuses: statuses)
            }
            .padding(24)
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
    }
}

private extension KeyPermission.Status? {
    var permissionIcon: String {
        switch self {
        case .granted: "checkmark.circle.fill"
        case .missing: "xmark.circle.fill"
        case .unknown: "questionmark.circle"
        case nil: "circle"
        }
    }

    var permissionColor: Color {
        switch self {
        case .granted: Color(hex: 0x30D158)
        case .missing: Color(hex: 0xFF6961)
        default: Tokens.textTertiary
        }
    }

    /// VoiceOver: the icon alone doesn't say granted or missing.
    var permissionWord: String {
        switch self {
        case .granted: " granted"
        case .missing: " missing"
        default: ""
        }
    }
}
