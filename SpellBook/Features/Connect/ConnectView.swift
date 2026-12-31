import SwiftUI

struct ConnectView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver
    @Environment(\.horizontalSizeClass) private var sizeClass
    @State var model: ConnectModel
    @FocusState private var focus: ConnectModel.Page?
    @AccessibilityFocusState private var titleFocused: Bool
    /// The window without the keyboard taken off, which is what decides the layout.
    @State private var window: CGSize?

    private var motion: Animation {
        reduceMotion ? .easeInOut(duration: 0.2) : .spring(duration: 0.8, bounce: 0.15)
    }

    var body: some View {
        GeometryReader { proxy in
            let full = window ?? proxy.size
            let layout = BookLayout.layout(window: full, regularWidth: sizeClass == .regular)
            let landscape = layout == .landscape
            // Upright, the page shrinks with the keyboard. In landscape the book keeps its size and place.
            let size = landscape ? full : proxy.size
            let book = BookLayout.placement(screen, layout, in: size)
            let unit = BookLayout.unit(landscape ? .landscape : .phone, in: size)
            // "it's open" stands in the middle, everything else at the right.
            let atRight = landscape && model.page != .opened
            // One view tree for both layouts, so that turning the iPad keeps the text and the focus.
            ZStack(alignment: .topLeading) {
                // In landscape the book stays put while the right side scrolls.
                if landscape {
                    ConnectBook(placement: book)
                }
                ScrollView {
                    ZStack(alignment: .top) {
                        if !landscape {
                            ConnectBook(placement: book)
                                .frame(width: proxy.size.width, height: 730 * unit)
                        }

                        content(height: proxy.size.height, window: size, layout: layout, book: book)
                            .padding(.horizontal, landscape ? 0 : 24)
                            .frame(maxWidth: atRight ? 450 * unit : 520)
                            .padding(.leading, atRight ? BookLayout.point(650, 0, .landscape, in: size).x : 0)
                            .frame(maxWidth: .infinity, alignment: atRight ? .leading : .center)
                            .id(model.page)
                            .transition(.opacity)
                    }
                    .frame(maxWidth: .infinity)
                }
                .scrollDismissesKeyboard(.interactively)
                .scrollPosition($scrollPosition)
            }
        }
        .background {
            // Measured inside `ignoresSafeArea`: outside it, the keyboard would still be taken off.
            Color.clear
                .onGeometryChange(for: CGSize.self, of: \.size) { window = $0 }
                .ignoresSafeArea()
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

    private var screen: BookLayout.Screen {
        switch model.page {
        case .cover: .cover
        case .server: .server
        case .key: .key
        case .opened: .opened
        }
    }

    @ViewBuilder private func content(
        height: CGFloat, window: CGSize, layout: BookLayout.Layout, book: BookLayout.Placement
    ) -> some View {
        let landscape = layout == .landscape
        let scale = BookLayout.unit(.phone, in: window)
        // Where a page starts, from the top of the landscape design or of the iPhone's.
        let top = { (upright: CGFloat, wide: CGFloat) in
            landscape ? BookLayout.point(0, wide, .landscape, in: window).y : upright * scale
        }
        switch model.page {
        case .cover:
            VStack(alignment: landscape ? .leading : .center, spacing: 12) {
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
                if landscape {
                    Spacer(minLength: 0)
                }
            }
            .multilineTextAlignment(landscape ? .leading : .center)
            .padding(.top, landscape ? 0 : 505 * scale)
            .padding(.bottom, landscape ? 0 : 40 * height / 844)
            .frame(minHeight: height)
        case .server:
            VStack(alignment: .leading, spacing: 22) {
                title("where do your photos live?")
                ServerField(model: model, focus: $focus)
                errorLine
                primaryButton
            }
            .padding(.top, top(292, 118))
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
            .padding(.top, top(278, 84))
            .padding(.bottom, 48)
        case .opened:
            title("it's open", size: 60)
                .padding(.top, book.middle.y + 180 * book.scale)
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
