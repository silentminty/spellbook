import SwiftUI

private extension View {
    func connectUnderline() -> some View {
        overlay(alignment: .bottom) {
            Rectangle().fill(Color(hex: 0xE8B65C)).frame(height: 1.5)
        }
    }
}

struct ServerField: View {
    @Bindable var model: ConnectModel
    var focus: FocusState<ConnectModel.Page?>.Binding

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Server URL").capsLabel()
            HStack(spacing: 10) {
                Image(systemName: "server.rack").foregroundStyle(Tokens.textSecondary).accessibilityHidden(true)
                TextField(
                    "", text: $model.urlText,
                    prompt: Text("https://photos.example.com").foregroundStyle(.white.opacity(0.45))
                )
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .keyboardType(.URL)
                .textContentType(.URL)
                .submitLabel(.next)
                .focused(focus, equals: .server)
                .onSubmit { model.next() }
                .foregroundStyle(.white)
                .accessibilityLabel("Server URL")

            }
            .frame(minHeight: 54)
            .connectUnderline()

            statusBadge
            switch model.check {
            case .tls(_, let host, let fp, let subject):
                VStack(alignment: .leading, spacing: 8) {
                    Label(
                        "\(host) uses a certificate this device doesn't trust.",
                        systemImage: "lock.trianglebadge.exclamationmark"
                    )
                    .font(.callout.weight(.medium)).foregroundStyle(.white)
                    if let subject { Text(subject).font(.caption).foregroundStyle(Tokens.textSecondary) }
                    if let fp {
                        Text("SHA-256 \(fp)").font(.caption2.monospaced()).foregroundStyle(Tokens.textSecondary)
                            .textSelection(.enabled)
                        Button("Trust this certificate") { model.trustCurrentCertificate() }
                            .font(.callout.weight(.semibold))
                            .padding(.horizontal, 16).frame(minHeight: 44)
                            .glassCapsule(fill: 0.16)
                            .foregroundStyle(.white)
                    }
                }
                .padding(14)
                .glass(cornerRadius: 18, fill: 0.08)
            case .failed(let msg):
                Text(msg).font(.footnote).foregroundStyle(Color(hex: 0xFFB4A8))
            case .ok where model.isInsecure:
                Label(
                    "This connection isn't encrypted. Use it only on a network you trust.",
                    systemImage: "lock.open.fill"
                )
                .font(.footnote).foregroundStyle(Color(hex: 0xFFD60A))
            default:
                EmptyView()
            }
        }
    }

    @ViewBuilder private var statusBadge: some View {
        switch model.check {
        case .checking:
            ProgressView().tint(.white).accessibilityLabel("Checking server")
        case .ok(_, let v):
            HStack(spacing: 4) {
                Image(systemName: "checkmark.circle.fill")
                Text(v.display).tabular()
            }
            .font(.footnote.weight(.bold))
            .foregroundStyle(Color(hex: 0x30D158))
            .transition(.opacity)
            .accessibilityElement(children: .combine)
            .accessibilityLabel("Server found, version \(v.display)")
        case .failed, .tls:
            Image(systemName: "xmark.circle.fill").foregroundStyle(Color(hex: 0xFF6961)).accessibilityLabel(
                "Server not reachable")
        case .idle:
            EmptyView()
        }
    }

}

struct KeyField: View {
    @Bindable var model: ConnectModel
    var focus: FocusState<ConnectModel.Page?>.Binding
    let submit: () -> Void
    @State private var showKey = false

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("API key").capsLabel()
            HStack(spacing: 10) {
                Image(systemName: "key.fill").foregroundStyle(Tokens.textSecondary).accessibilityHidden(true)
                Group {
                    if showKey {
                        TextField(
                            "", text: $model.keyText,
                            prompt: Text("Paste your key").foregroundStyle(.white.opacity(0.45)))
                    } else {
                        SecureField(
                            "", text: $model.keyText,
                            prompt: Text("Paste your key").foregroundStyle(.white.opacity(0.45)))
                    }
                }
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .focused(focus, equals: .key)
                .submitLabel(.go)
                .onSubmit(submit)
                .foregroundStyle(.white)
                .accessibilityLabel("API key")
                Button {
                    showKey.toggle()
                } label: {
                    Image(systemName: showKey ? "eye.slash" : "eye").frame(width: 44, height: 44)
                }
                .foregroundStyle(Tokens.textSecondary)
                .accessibilityLabel(showKey ? "Hide key" : "Show key")
                Button {
                    if let s = UIPasteboard.general.string {
                        model.keyText = s.trimmingCharacters(in: .whitespacesAndNewlines)
                    }
                } label: {
                    Text("Paste").font(.footnote.weight(.bold)).padding(.horizontal, 12).frame(minHeight: 44)
                }
                .foregroundStyle(.white)
                .glassCapsule(fill: 0.16)
                .frame(minHeight: 44)
            }
            .frame(minHeight: 54)
            .connectUnderline()
        }
    }

}
