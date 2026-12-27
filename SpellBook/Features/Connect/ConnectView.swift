import SwiftUI

struct ConnectView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver
    @State var model: ConnectModel
    @FocusState private var focus: ConnectModel.Page?
    @AccessibilityFocusState private var titleFocused: Bool

    private var motion: Animation {
        reduceMotion ? .easeInOut(duration: 0.2) : .spring(duration: 0.8, bounce: 0.15)
    }

    var body: some View {
        GeometryReader { proxy in
            let height = proxy.size.height
            let scale = min(height / 844, proxy.size.width / 390)
            ScrollView {
                ZStack(alignment: .top) {
                    ConnectBook(page: model.page, scale: scale)
                        .frame(width: 390 * scale, height: 730 * scale)

                    content(height: height, scale: scale)
                        .padding(.horizontal, 24)
                        .frame(maxWidth: 520)
                        .id(model.page)
                        .transition(.opacity)
                }
                .frame(maxWidth: .infinity)
            }
            .scrollDismissesKeyboard(.interactively)
            .scrollPosition($scrollPosition)
        }
        .ignoresSafeArea(.container, edges: .vertical)
        .background(Color(hex: 0x070121).ignoresSafeArea())
        .foregroundStyle(.white)
        .overlay(alignment: .topLeading) {
            if model.page == .server || model.page == .key {
                Button {
                    model.back()
                } label: {
                    Image(systemName: "chevron.left").font(.headline)
                        .frame(width: 44, height: 44)
                        .background(.white.opacity(0.12), in: Circle())
                }
                .buttonStyle(.plain)
                .foregroundStyle(.white)
                .accessibilityLabel("Back")
                .padding(.leading, 16).padding(.top, 8)
            }
        }
        .animation(motion, value: model.page)
        .task { await model.start(app: app, reduceMotion: reduceMotion) }
        .onChange(of: model.page, initial: true) { _, page in
            scrollPosition.scrollTo(edge: .top)
            focus = nil
            if !voiceOver {
                if page == .server && model.urlText.isEmpty { focus = .server }
                if page == .key && model.keyText.isEmpty { focus = .key }
            }
        }
        .onChange(of: model.missingNote) { _, note in
            if let note { AccessibilityNotification.Announcement(note).post() }
        }
        .onChange(of: model.error) { _, error in
            if let error { AccessibilityNotification.Announcement(error).post() }
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .background { model.finishOpening() }
        }
        .task(id: model.page) {
            guard model.page == .opened else { return }
            if !reduceMotion && scenePhase != .background {
                try? await Task.sleep(for: .seconds(1))
            }
            model.finishOpening()
        }
    }

    @State private var scrollPosition = ScrollPosition(edge: .top)

    @ViewBuilder private func content(height: CGFloat, scale: CGFloat) -> some View {
        switch model.page {
        case .cover:
            VStack(spacing: 12) {
                Spacer(minLength: 0)
                title("spellbook", size: 58)
                Text("Open it, and your photos come out.").font(.title3)
                    .foregroundStyle(Tokens.textSecondary).padding(.bottom, 12)
                errorLine
                primaryButton
                goldButton("Try with sample photos") {
                    model.open { try app.openSamples() }
                }
                .accessibilityHint("Uses the photos that come with SpellBook. No server needed.")
                Text("Unofficial. Not affiliated with Immich or FUTO.")
                    .font(.caption).foregroundStyle(Tokens.textSecondary)
            }
            .multilineTextAlignment(.center)
            .padding(.top, 505 * scale)
            .padding(.bottom, 40 * height / 844)
            .frame(minHeight: height)
        case .server:
            VStack(alignment: .leading, spacing: 22) {
                title("where do your photos live?")
                ServerField(model: model, focus: $focus)
                errorLine
                primaryButton
            }
            .padding(.top, 292 * scale)
            .padding(.bottom, 48)
        case .key:
            VStack(alignment: .leading, spacing: 18) {
                title("and the magic words?")
                KeyField(model: model, focus: $focus, submit: advance)
                errorLine
                if let note = model.missingNote {
                    Text(note).font(.footnote).foregroundStyle(Color(hex: 0xFFB4A8))
                }
                primaryButton
                PermissionList(statuses: model.permissions)
                Text("Make a key in Immich web › Account Settings › API Keys.")
                    .font(.footnote).foregroundStyle(Tokens.textSecondary)
            }
            .padding(.top, 278 * scale)
            .padding(.bottom, 48)
        case .opened:
            title("it's open", size: 60)
                .padding(.top, 655 * scale)
                .padding(.bottom, 48)
        }
    }

    private func title(_ words: String, size: CGFloat = 44) -> some View {
        Text(words).titleStyle(size)
            .accessibilityAddTraits(.isHeader)
            .accessibilityFocused($titleFocused)
            .onAppear { titleFocused = true }
    }

    @ViewBuilder private var errorLine: some View {
        if let error = model.error {
            Label(error, systemImage: "exclamationmark.triangle.fill")
                .font(.callout).foregroundStyle(Color(hex: 0xFFB4A8))
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var primaryButton: some View {
        goldButton(model.buttonTitle, action: advance)
            .disabled(!model.canAdvance)
            .opacity(model.canAdvance ? 1 : 0.5)
    }

    private func advance() {
        guard model.canAdvance else { return }
        if model.page == .key {
            focus = nil
            Task { await model.connect(app: app, reduceMotion: reduceMotion) }
        } else {
            model.next()
        }
    }

    private func goldButton(_ words: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(words).font(.headline)
                .foregroundStyle(Color(hex: 0x14100A))
                .padding(.horizontal, 16)
                .frame(maxWidth: .infinity, minHeight: 56)
                .background(
                    LinearGradient(
                        colors: [Color(hex: 0xFFE2A0), Color(hex: 0xE0A03C)],
                        startPoint: .top, endPoint: .bottom), in: Capsule()
                )
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
    }
}
