import SwiftUI

/// The API-key permissions the app uses, required ones first, each with a mark for the result of the last check. Used on
/// Connect and in Settings; with `showsUses`, also what each is for (the info sheet).
struct PermissionList: View {
    let statuses: [String: KeyPermission.Status]
    var showsUses = false
    @Environment(AppModel.self) private var app
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var showsInfo = false
    @State private var revealed = 0

    private let gold = Color(hex: 0xFFD48A)
    /// Two columns only while the longest name fits in half the width.
    private var oneColumn: Bool { showsUses || typeSize > .xLarge }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 8) {
                Text("Required").font(.headline).foregroundStyle(gold).accessibilityAddTraits(.isHeader)
                if showsUses {
                    caption("SpellBook can't open without these three.")
                }
                column(KeyPermission.requiredOnes[...], offset: 0)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(16)
            .background(gold.opacity(0.12), in: RoundedRectangle(cornerRadius: 18))
            .overlay(RoundedRectangle(cornerRadius: 18).strokeBorder(Color(hex: 0xE8B65C), lineWidth: 1.5))

            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 4) {
                    Text("Optional").font(.headline).foregroundStyle(.white).accessibilityAddTraits(.isHeader)
                    if !showsUses {
                        Button {
                            showsInfo = true
                        } label: {
                            Image(systemName: "info.circle").font(.body.weight(.semibold))
                                .frame(width: Tokens.tapTarget, height: Tokens.tapTarget).contentShape(Rectangle())
                        }
                        .buttonStyle(.plain).foregroundStyle(app.ambient.accent)
                        .accessibilityLabel("What the permissions are for")
                    }
                }
                caption(showsUses ? "Leave one out and only that feature is off." : "Each adds a feature")
                let optional = KeyPermission.optionalOnes
                let start = KeyPermission.requiredOnes.count
                if oneColumn {
                    column(optional[...], offset: start)
                } else {
                    let split = (optional.count + 1) / 2
                    HStack(alignment: .top, spacing: 10) {
                        column(optional.prefix(split), offset: start)
                        column(optional.dropFirst(split), offset: start + split)
                    }
                }
            }
        }
        .sheet(isPresented: $showsInfo) { PermissionInfoSheet(statuses: statuses) }
        .task(id: statuses) {
            revealed = 0
            guard !statuses.isEmpty, !reduceMotion, !showsUses else { return }
            for index in KeyPermission.all.indices {
                if index > 0 { try? await Task.sleep(for: .milliseconds(65)) }
                guard !Task.isCancelled else { return }
                revealed = index + 1
            }
        }
    }

    private func caption(_ words: String) -> some View {
        Text(words).font(.footnote).foregroundStyle(Tokens.textSecondary)
            .fixedSize(horizontal: false, vertical: true)
    }

    private func column(_ permissions: ArraySlice<KeyPermission>, offset: Int) -> some View {
        VStack(alignment: .leading, spacing: showsUses ? 14 : 8) {
            ForEach(permissions.enumerated(), id: \.element.id) { index, permission in
                let status = statuses[permission.id]
                let mark = showsUses || reduceMotion || offset + index < revealed ? status : nil
                let group = permission.required ? "required" : "optional"
                VStack(alignment: .leading, spacing: 4) {
                    HStack(alignment: .firstTextBaseline, spacing: 5) {
                        Image(systemName: mark.permissionIcon)
                            .foregroundStyle(mark.permissionColor)
                            .contentTransition(.symbolEffect(.replace))
                            .animation(.easeOut(duration: 0.15), value: mark)
                        Text(permission.id).foregroundStyle(mark == .missing ? mark.permissionColor : .white)
                            .lineLimit(oneColumn ? nil : 1)
                            .minimumScaleFactor(oneColumn ? 1 : 0.8)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .font(.footnote.monospaced())
                    if showsUses { caption(permission.use) }
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(
                    "\(permission.id), \(group), \(status.permissionWord)" + (showsUses ? ". " + permission.use : ""))
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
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
                    Text("Permissions").font(.title2.weight(.bold)).foregroundStyle(.white)
                        .accessibilityAddTraits(.isHeader)
                    Spacer()
                    GlassIconButton(systemName: "xmark", label: "Close") { dismiss() }
                }
                PermissionList(statuses: statuses, showsUses: true)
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
        case .granted: "granted"
        case .missing: "missing"
        case .unknown: "unknown"
        case nil: "not checked"
        }
    }
}
