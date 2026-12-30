import SwiftUI

/// Data the Home screen derives from the newest buckets.
@MainActor struct HomeData {
    let today: Date
    /// Today’s items, newest first.
    let day: [Asset]
    /// The newest days that have photos (at most `maxDays`), newest first. Days with no
    /// photos are skipped, so the days can be weeks apart.
    let week: [(day: Date, assets: [Asset])]
    /// The day row's title: "This week" when every day is within the last 7 days, a range
    /// such as "Nov 9 – 15" when they fit in one older week, else "Recent photos".
    let weekTitle: String
    /// The days are spread over more than a week, so tiles show dates rather than weekdays.
    let weekShowsDates: Bool
    /// The day Home shows when nothing is picked: today, or the newest day with photos when today has none.
    let lead: [Asset]
    /// The day `lead` comes from, at local midnight.
    var leadDay: Date? { lead.first.map { LocalClock.startOfDay($0.localDate) } }
    /// What the header's return button says: back to today, or back to the newest day.
    var returnLabel: String { day.isEmpty ? "Latest" : "Today" }
    let emptyMessage: String?

    static let maxDays = 7

    init(_ store: TimelineStore, now: Date = .now, maxDays: Int = HomeData.maxDays) {
        let buckets = store.shownBuckets.prefix(2)
        let loaded = buckets.flatMap { $0.shown ?? [] }
        let offset = TimeZone.autoupdatingCurrent.secondsFromGMT(for: now)
        let today = LocalClock.startOfDay(LocalClock.local(fromUTC: now, offsetHours: Double(offset) / 3600))
        self.today = today
        day = loaded.filter { LocalClock.startOfDay($0.localDate) == today }
        let waiting = !store.listLoaded || store.isLoadingList || buckets.contains { $0.shown == nil }
        emptyMessage = loaded.isEmpty && !waiting && store.error == nil ? "No photos yet" : nil
        guard !loaded.isEmpty else {
            week = []; weekTitle = "This week"; weekShowsDates = false; lead = []
            return
        }
        var days: [(Date, [Asset])] = []
        for a in loaded {
            let d = LocalClock.startOfDay(a.localDate)
            if let i = days.firstIndex(where: { $0.0 == d }) {
                days[i].1.append(a)
            } else if days.count == maxDays {
                break
            } else {
                days.append((d, [a]))
            }
        }
        week = days.map { (day: $0.0, assets: $0.1) }
        lead = Self.lead(day: day, week: week)

        let cal = LocalClock.calendar
        let newestDay = days.first!.0, oldestDay = days.last!.0
        let span = cal.dateComponents([.day], from: oldestDay, to: newestDay).day ?? 0
        let age = cal.dateComponents([.day], from: oldestDay, to: today).day ?? 0
        weekShowsDates = span >= 7
        if weekShowsDates {
            weekTitle = "Recent photos"
        } else if age < 7 {
            weekTitle = "This week"
        } else {
            weekTitle = Self.range(oldestDay, newestDay, today: today)
        }
    }

    /// "Nov 9 – 15", "Nov 28 – Dec 3", with the year added when it isn't this year.
    private static func range(_ from: Date, _ to: Date, today: Date) -> String {
        let cal = LocalClock.calendar
        let end =
            cal.isDate(from, equalTo: to, toGranularity: .month)
            ? String(cal.component(.day, from: to))
            : LocalClock.string(to, .dayMonth)
        let year =
            cal.component(.year, from: to) == cal.component(.year, from: today)
            ? "" : ", \(cal.component(.year, from: to))"
        return "\(LocalClock.string(from, .dayMonth)) – \(end)\(year)"
    }

    /// The items for the selected day, or `lead` when there is no selection.
    func items(on picked: Date?) -> [Asset] {
        guard let picked, let match = week.first(where: { $0.day == picked }) else { return lead }
        return match.assets
    }

    /// Today's items, or the newest day's when today has none (so Home's fan is never empty while photos exist).
    nonisolated static func lead(day: [Asset], week: [(day: Date, assets: [Asset])]) -> [Asset] {
        day.isEmpty ? week.first?.assets ?? [] : day
    }
}

private struct HomeBucketKey: Equatable {
    let id: String
    let count: Int
}

/// 5.2 Home — recent photos.
struct HomeView: View {
    /// Fan height that fills the screen down to its bottom edge, so the spell deck (22 pt below
    /// the day row) starts just past it and shows up on scroll. The search button floats over
    /// the day row. Visible height plus the bottom safe area, less the top padding, header,
    /// row and the 22 pt gaps.
    private func fanHeight(hasRow: Bool) -> CGFloat {
        guard viewportHeight > 0 else { return 300 }
        let row = hasRow ? 22 + rowHeight : 0
        let h = viewportHeight + bottomInset - 8 - headerHeight - 22 - row - 22
        return min(max(h, 260), 540)
    }

    @Environment(Session.self) private var session
    @Environment(Router.self) private var router
    @Environment(AppModel.self) private var app
    @Environment(\.horizontalSizeClass) private var hSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase
    /// The spells both layouts show.
    @State private var deck = SpellDeck()
    /// The day the fan shows. A nil selection follows today.
    @State private var pickedDay: Date?
    /// The photo the Viewer shows, opened from the fan.
    @State private var viewedID: String?
    /// Measured to size the fan so the header, fan and day row fill the screen above the
    /// dial bar, with the spell deck starting just below it.
    @State private var viewportHeight: CGFloat = 0
    @State private var bottomInset: CGFloat = 0
    @State private var headerHeight: CGFloat = 73
    @State private var rowHeight: CGFloat = 166

    var body: some View {
        let buckets = session.timeline.shownBuckets.prefix(2)
        ZStack {
            if deck.arrangement.layout == .table {
                TableHomeView(
                    deck: deck,
                    stationary: SpellLayoutStyle.stationary(
                        isPad: deck.isPad, regular: hSize == .regular))
            } else if hSize == .regular && deck.isPad {
                PadBentoView(deck: deck)
            } else if hSize == .regular {
                // A large iPhone on its side.
                PadHomeView(deck: deck)
            } else {
                phone
            }
        }
        .overlay(alignment: .bottomTrailing) {
            // iPad's Bento has Search in its header, where it covers no tile.
            if hSize == .regular && !deck.editing && router.selectedAssetForInspector == nil
                && !(deck.isPad && deck.arrangement.layout == .bento)
            {
                SearchOrb { router.openSearch() }.padding(24)
                    .accessibilitySortPriority(deck.isPad && deck.arrangement.layout == .table ? -200 : 0)
            }
        }
        .modifier(SpellDeckHost(deck: deck))
        // Also from Bento: the lamp's welcome round is only for an app that has just been opened.
        .onChange(of: deck.editing) { if deck.editing && deck.isPad { PadWelcome.shared.end(.editing) } }
        .onChange(of: router.showsRoot(of: .home)) { _, shows in
            if !shows && deck.isPad { PadWelcome.shared.end(.page) }
        }
        .task(id: buckets.map { HomeBucketKey(id: $0.id, count: $0.count) }) {
            for bucket in buckets {
                session.timeline.ensureLoaded(bucket)
            }
            if let first = buckets.first { await session.timeline.load(first) }
            guard !Task.isCancelled else { return }
            session.pipeline.prefetch(HomeData(session.timeline).lead.prefix(4).map(\.id), .preview)
        }
        // Photos uploaded while Home is open.
        .task(id: scenePhase) {
            guard scenePhase == .active else { return }
            while true {
                do { try await Task.sleep(for: .seconds(60)) } catch { return }
                await session.refreshPhotos()
            }
        }
        .refreshable {
            if await !session.refreshPhotos(reloadNewest: true) {
                session.actions.show(Toast(message: "Couldn't check for new photos", isError: true), seconds: 3)
            }
        }
    }

    private var phone: some View {
        let data = HomeData(session.timeline)
        let shown = data.items(on: pickedDay)
        let shownDay = shown.first.map { LocalClock.startOfDay($0.localDate) }
        let hasRow = data.week.count > 1 || (!data.week.isEmpty && data.day.isEmpty)
        return ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                HomeHeader(
                    lead: shown.first, today: data.today, returnLabel: data.returnLabel,
                    onToday: shownDay == data.leadDay || shownDay == nil
                        ? nil
                        : {
                            withAnimation(reduceMotion ? Motion.fade : Motion.spring) { pickedDay = nil }
                        }
                ).padding(.horizontal, 20).rise()
                    .onGeometryChange(for: CGFloat.self) {
                        $0.size.height
                    } action: {
                        headerHeight = $0
                    }
                    // While the spells are arranged, an edit bar at the top takes the header's place.
                    .opacity(deck.editing && !HomeEditControls<EmptyView, EmptyView>.atBottom ? 0 : 1)
                    .allowsHitTesting(!deck.editing)
                    .accessibilityHidden(deck.editing)
                HomeFan(shown: shown, emptyMessage: data.emptyMessage, maxCardWidth: 0.88, viewedID: $viewedID)
                    .frame(height: fanHeight(hasRow: hasRow))
                    // While editing, a tap above the spells is a tap on an empty spot.
                    .allowsHitTesting(!deck.editing)
                if hasRow {
                    ThisWeekRow(data: data, selected: shownDay) { day in
                        session.pipeline.prefetch(data.items(on: day).prefix(4).map(\.id), .preview)
                        Haptics.tick()
                        withAnimation(reduceMotion ? Motion.fade : Motion.spring) { pickedDay = day }
                    }
                    .rise(delay: 0.12)
                    .allowsHitTesting(!deck.editing)
                    .onGeometryChange(for: CGFloat.self) {
                        $0.size.height
                    } action: {
                        rowHeight = $0
                    }
                }
                SpellDeckView(deck: deck).padding(.horizontal, 20)
            }
            .padding(.top, 8)
            .padding(.bottom, 130)
            .background { SpellEditEnd(deck: deck) }
        }
        .scrollIndicators(.hidden)
        #if DEBUG
            .modifier(DebugScroll(key: "debugHomeScroll", ready: deck.data != nil))
        #endif
        // The scroll view's own height already leaves out the safe areas (its scroll
        // geometry's insets would take them off a second time).
        .onGeometryChange(for: CGFloat.self) {
            $0.size.height
        } action: {
            viewportHeight = $0
        }
        .onGeometryChange(for: CGFloat.self) {
            $0.safeAreaInsets.bottom
        } action: {
            bottomInset = $0
        }
        .background(AmbientBackground())
        // After the background, which rests with the rest while Home scrolls.
        .modifier(HomeScrollActivity())
        .toolbar(.hidden, for: .navigationBar)
        .modifier(SpellEditChrome(deck: deck))
        .onChange(of: shown.first?.id, initial: true) {
            if let a = shown.first { session.ambient.focus(thumbhash: a.thumbhash, key: "home-\(a.id)") }
        }
        .onChange(of: scenePhase) {
            if scenePhase == .background { pickedDay = nil }
        }
    }
}

/// Day title and account button. `lead` is the newest item of the day on show.
struct HomeHeader: View {
    let lead: Asset?
    let today: Date
    /// "Today", or "Latest" when today has no photos and Home falls back to the newest day.
    var returnLabel = "Today"
    var onToday: (() -> Void)? = nil
    /// The title shrinks to stay on one line, for a page where nothing moves down to make room for a second.
    var oneLine = false
    var titleSize: CGFloat = 60
    var titleWidth: CGFloat?
    var editTable: (() -> Void)?
    @Environment(Session.self) private var session
    @Environment(Router.self) private var router
    @Environment(AppModel.self) private var app

    var body: some View {
        HStack(alignment: .top) {
            HomeDayTitle(lead: lead, today: today, oneLine: oneLine, titleSize: titleSize)
                .frame(maxWidth: titleWidth, alignment: .leading)
                .allowsHitTesting(titleWidth == nil)
                .accessibilityElement(children: .combine)
                .accessibilitySortPriority(titleWidth == nil ? 0 : 2)
            Spacer()
            if let onToday {
                Button(returnLabel, action: onToday)
                    .buttonStyle(GlassPillStyle())
            }
            if let editTable {
                TableEditButton(start: editTable)
            }
            AccountMenu().accessibilitySortPriority(titleWidth == nil ? 0 : 1)
        }
    }

    static func title(for localDate: Date?, today: Date) -> String {
        guard let localDate else { return "Today" }
        let days =
            LocalClock.calendar.dateComponents([.day], from: LocalClock.startOfDay(localDate), to: today).day ?? 0
        switch days {
        case 0: return "Today"
        case 1: return "Yesterday"
        case 2..<7: return LocalClock.string(localDate, .weekdayLong)
        default: return LocalClock.string(localDate, .dayMonthLong)
        }
    }
}

/// The day line over the day's large title.
struct HomeDayTitle: View {
    let lead: Asset?
    let today: Date
    var oneLine = false
    var titleSize: CGFloat = 60

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(kicker).capsLabel().tabular().contentTransition(.opacity).lineLimit(oneLine ? 1 : nil)
                .minimumScaleFactor(oneLine ? 0.6 : 1)
            Text(HomeHeader.title(for: lead?.localDate, today: today))
                .titleStyle(titleSize, lines: oneLine ? 1 : 2)
                .contentTransition(.opacity)
        }
    }

    private var kicker: String {
        let date = lead?.localDate ?? today
        var parts = [LocalClock.string(date, .weekdayShort), LocalClock.string(date, .dayMonth)]
        if let city = lead?.city { parts.append(city) }
        return parts.joined(separator: " · ")
    }
}

/// Account button: server, Trash, Settings, sign out.
struct AccountMenu: View {
    var size = Tokens.tapTarget
    @Environment(Session.self) private var session
    @Environment(Router.self) private var router
    @Environment(AppModel.self) private var app

    var body: some View {
        Menu {
            Section(session.user.map { "\($0.name) · \(session.serverName)" } ?? session.serverName) {
                if !session.isSample, let v = session.version { Text("Immich \(v.display)") }
            }
            Button {
                router.push(.trash)
            } label: {
                Label("Trash", systemImage: "trash")
            }
            Button {
                router.push(.settings)
            } label: {
                Label("Settings", systemImage: "gearshape")
            }
            Divider()
            Button(role: .destructive) {
                app.signOut()
            } label: {
                Label(
                    session.isSample ? "Leave sample photos" : "Sign out",
                    systemImage: "rectangle.portrait.and.arrow.right")
            }
        } label: {
            Text(initials)
                .font(.subheadline.weight(.bold))
                .foregroundStyle(.white)
                .frame(width: size, height: size)
                .glassCircle(fill: 0.10)
        }
        .accessibilityLabel("Account")
    }

    /// Up to two initials from the user's name.
    private var initials: String {
        let words = (session.user?.name ?? "").split(separator: " ")
        let letters = words.prefix(2).compactMap(\.first).map(String.init).joined().uppercased()
        return letters.isEmpty ? "?" : letters
    }
}

// MARK: - Hero: 3D fanned stack

/// The Viewer may end on a different photo of the day. Turn the fan to it before Home returns.
struct HomeFan: View {
    let shown: [Asset]
    let emptyMessage: String?
    let maxCardWidth: CGFloat
    @Binding var viewedID: String?
    var bentoClip: HomeProbe? = nil
    @Environment(Session.self) private var session
    @Environment(Router.self) private var router

    var body: some View {
        FanStackHero(
            assets: shown, emptyMessage: emptyMessage, maxCardWidth: maxCardWidth, viewedID: viewedID,
            bentoClip: bentoClip
        ) { a in
            viewedID = nil
            router.openViewer(a, in: session.timeline, zoomID: FanStackHero.zoomID, fromFan: true) { photo in
                // Photos of other days don't concern the fan.
                if shown.contains(where: { $0.id == photo.id }) { viewedID = photo.id }
            }
        }
    }
}

/// The newest day's items as a fan of four cards. Swiping cycles through every item of
/// the day, not just the four on screen. When the day changes the cards deal in from
/// below, front card first.
struct FanStackHero: View {
    let assets: [Asset]  // one day's items, newest first
    var emptyMessage: String? = nil
    /// The widest a card may be, as a fraction of the available width. Above 0.56 the side
    /// cards spread no further than at 0.56, so bigger cards bleed past the edges instead.
    var maxCardWidth: CGFloat = 0.56
    /// The photo the Viewer went on to. The fan turns to it, so the Viewer closes into the card it shows.
    var viewedID: String? = nil
    var bentoClip: HomeProbe? = nil
    let onOpen: (Asset) -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.zoomNamespace) private var zoomNamespace
    @State private var front = 0
    @State private var drag: CGFloat = 0
    /// The day whose cards have been dealt. While it differs from the day on show,
    /// cards sit below and hidden, then spring up once it catches up.
    @State private var dealtDay: Int?
    @Environment(Router.self) private var router
    @Environment(Session.self) private var session
    @State private var spot = FanSpot()

    /// The front card, as the place the Viewer grows out of.
    static let zoomID = "home-fan-front"

    private var dayKey: Int? { assets.first.map { LocalClock.dayKey($0.localDate) } }
    private var isDealt: Bool { dealtDay == dayKey }

    /// Where each card sits, front first: x offset as a fraction of card width, tilt, and turn around the y axis.
    private struct Slot { let x: CGFloat; let tilt: Double; let turn: Double }
    private static let slots = [
        Slot(x: 0.10, tilt: 3, turn: -4),
        Slot(x: 0.44, tilt: 14, turn: -18),
        Slot(x: -0.155, tilt: -5, turn: 8),
        Slot(x: -0.44, tilt: -14, turn: 18),
    ]

    var body: some View {
        GeometryReader { g in
            let h = min(g.size.height - 20, g.size.width * maxCardWidth / 0.786)
            let w = h * 0.786
            let spread = min(w, g.size.width * 0.56)  // card width the slot offsets scale by
            ZStack {
                if assets.isEmpty, let emptyMessage {
                    Text(emptyMessage).foregroundStyle(Tokens.textSecondary)
                }
                ForEach(Array(visible.enumerated()), id: \.element.id) { depth, a in
                    card(a, depth: depth, w: w, h: h, spread: spread)
                }
            }
            .frame(width: g.size.width, height: g.size.height)
            .background { zoomPlace(width: w, height: h, spread: spread).offset(x: slot(0).x * spread) }
            .overlay(alignment: .bottom) {
                caption
                    .opacity(isDealt && !router.fanPhotoAway ? 1 : 0)
                    .animation(Motion.fade.delay(isDealt && !reduceMotion ? 0.2 : 0), value: isDealt)
                    .offset(x: slot(0).x * spread + drag)
                    .padding(.bottom, (g.size.height - h) / 2 + 22)
            }
        }
        .gesture(
            HorizontalPan { translation, finished in
                guard finished else {
                    drag = translation.width
                    return
                }
                if abs(translation.width) > 60, assets.count > 1 {
                    turn(next: translation.width < 0)
                } else {
                    withAnimation(Motion.spring) { drag = 0 }
                }
            }
        )
        // On iPad a pinch zooms the photo grid below. Two fingers on the fan aren't meant for that.
        .gesture(MagnifyGesture(minimumScaleDelta: 0))
        .onChange(of: assets.first?.id) { front = 0 }
        .onChange(of: viewedID) {
            // Unseen, under the Viewer.
            if let index = assets.firstIndex(where: { $0.id == viewedID }) { front = index }
        }
        .onChange(of: dayKey, initial: true) { dealtDay = dayKey }
        .onAppear {
            spot.clip = bentoClip
            router.fanSpot = spot
        }
        .modifier(
            BentoFanInput(applies: bentoClip != nil, canFocus: !assets.isEmpty, turn: turn) {
                if let a = visible.first { onOpen(a) }
            }
        )
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(fanLabel)
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { if let a = visible.first { onOpen(a) } }
        .accessibilityAction(named: "Next photo") { front = (current + 1) % max(1, assets.count) }
        .accessibilityAction(named: "Previous photo") {
            front = (current + max(1, assets.count) - 1) % max(1, assets.count)
        }
    }

    private func turn(next: Bool) {
        guard assets.count > 1 else { return }
        withAnimation(reduceMotion ? Motion.fade : Motion.spring) {
            front = (current + (next ? 1 : assets.count - 1)) % assets.count
            drag = 0
        }
        Haptics.tick()
    }

    /// Where the front card is, upright: the cards themselves are tilted and never stand still.
    @ViewBuilder private func zoomPlace(width: CGFloat, height: CGFloat, spread: CGFloat) -> some View {
        let _ = describeSpot(spread: spread)
        if let zoomNamespace, !assets.isEmpty {
            PhotoFlightAnchorView(anchor: spot.anchor).frame(width: width, height: height)
                .matchedTransitionSource(id: Self.zoomID, in: zoomNamespace) { source in
                    source.clipShape(RoundedRectangle(cornerRadius: 28, style: .continuous))
                }
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
    }

    /// What the flight to the Viewer and back needs to know about the cards.
    private func describeSpot(spread: CGFloat) {
        let ids = visible.map(\.id)
        spot.leans = ids.indices.map { depth in
            let s = slot(depth)
            return FanLean(
                x: (s.x - slot(0).x) * spread, tilt: s.tilt, turn: s.turn, scale: depth == 0 ? 1 : 0.94)
        }
        spot.pictures = { [pipeline = session.pipeline] in ids.map { pipeline.bestCached($0) } }
        let anchor = spot.anchor, id = visible.first?.id
        anchor.cornerRadius = 28
        anchor.refresh = { [weak anchor, pipeline = session.pipeline] in
            guard let anchor else { return }
            guard let id, let view = anchor.view, let image = pipeline.bestCached(id) else { return anchor.pose = nil }
            anchor.pose = PhotoFlightPose(
                assetID: id, image: image, frame: SpinProjector.fillRect(image: image.size, in: view.bounds))
        }
    }

    private var current: Int { assets.isEmpty ? 0 : front % assets.count }

    /// VoiceOver label for the fan: the front photo and its position, or the empty message.
    private var fanLabel: String {
        guard let first = visible.first else { return emptyMessage ?? "" }
        return "\(first.accessibilityLabel), \(current + 1) of \(assets.count)"
    }

    /// The four cards on screen, front first.
    private var visible: [Asset] {
        guard !assets.isEmpty else { return [] }
        return (0..<min(4, assets.count)).map { assets[(current + $0) % assets.count] }
    }

    private func slot(_ depth: Int) -> Slot {
        visible.count == 1 ? Slot(x: 0, tilt: 0, turn: 0) : Self.slots[min(depth, Self.slots.count - 1)]
    }

    @ViewBuilder
    private func card(_ a: Asset, depth: Int, w: CGFloat, h: CGFloat, spread: CGFloat) -> some View {
        let s = slot(depth)
        let isFront = depth == 0
        AssetImage(id: a.id, thumbhash: a.thumbhash, size: isFront ? .preview : .thumbnail, progressive: true)
            .frame(width: w, height: h)
            .clipShape(RoundedRectangle(cornerRadius: 28, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 28, style: .continuous).strokeBorder(
                    Color.white.opacity(0.22), lineWidth: 1)
            )
            .modifier(SheenIf(on: isFront))
            .overlay(alignment: .bottomTrailing) { if a.isOnlyOnPhone { NotUploadedIcon(size: 13).padding(18) } }
            // On their way to the Viewer or back.
            .opacity(router.fanPhotoAway ? 0 : 1)
            .shadow(color: .black.opacity(0.45), radius: 24, y: 14)
            .bob(amplitude: 5, period: 5, phase: Double(depth) * 0.25) { [spot] in spot.bobs[depth] = $0 }
            .rotation3DEffect(
                .degrees(s.turn + (isFront ? Double(drag / 12) : 0)), axis: (x: 0, y: 1, z: 0), perspective: 0.3
            )
            .rotationEffect(.degrees(s.tilt))
            .scaleEffect(isFront ? 1 : 0.94)
            .offset(x: s.x * spread + (isFront ? drag : 0))
            .scaleEffect(isDealt || reduceMotion ? 1 : 0.5, anchor: .bottom)
            .offset(y: isDealt || reduceMotion ? 0 : h * 0.7)
            .opacity(isDealt ? 1 : 0)
            .animation(reduceMotion ? Motion.fade : Motion.spring.delay(Double(depth) * 0.06), value: isDealt)
            .zIndex(Double(10 - depth))
            .onTapGesture {
                if isFront {
                    onOpen(a)
                } else {
                    withAnimation(Motion.spring) { front = (current + depth) % assets.count }
                }
            }
            .transition(.opacity.combined(with: .scale(scale: 0.9)))
    }

    @ViewBuilder private var caption: some View {
        if let a = visible.first {
            PhotoChip {
                if a.isVideo, let d = a.durationMs {
                    Image(systemName: "play.fill").font(.caption2)
                    Text(LocalClock.duration(ms: d)).tabular()
                    Text("·")
                }
                Text(LocalClock.clock(a.localDate)).tabular()
                if assets.count > 1 {
                    Text("·")
                    Text("\(current + 1) of \(assets.count)").tabular().contentTransition(.numericText())
                }
            }
            .allowsHitTesting(false)
            .accessibilityHidden(true)
        }
    }
}

/// Only the regular-width iPad Bento fan takes keys and trackpad swipes.
private struct BentoFanInput: ViewModifier {
    /// Never changes for a fan: switching branches would build its cards anew.
    let applies: Bool
    let canFocus: Bool
    let turn: (Bool) -> Void
    let open: () -> Void
    @Environment(\.isEnabled) private var isEnabled

    func body(content: Content) -> some View {
        if applies {
            content
                .gesture(FanScroll(turn: turn))
                .focusable(canFocus && isEnabled)
                .onKeyPress(keys: [.leftArrow, .rightArrow, .return, .space], phases: .down) { press in
                    if press.key == .leftArrow || press.key == .rightArrow {
                        turn(press.key == .rightArrow)
                    } else {
                        open()
                    }
                    return .handled
                }
        } else {
            content
        }
    }
}

/// Claim only a sideways trackpad swipe. A vertical one belongs to the page's scroll view.
private struct FanScroll: UIGestureRecognizerRepresentable {
    let turn: (Bool) -> Void

    func makeCoordinator(converter: CoordinateSpaceConverter) -> Coordinator { Coordinator() }

    func makeUIGestureRecognizer(context: Context) -> UIPanGestureRecognizer {
        let pan = UIPanGestureRecognizer()
        pan.allowedTouchTypes = []
        pan.allowedScrollTypesMask = .continuous
        pan.delegate = context.coordinator
        return pan
    }

    func handleUIGestureRecognizerAction(_ pan: UIPanGestureRecognizer, context: Context) {
        guard pan.state == .ended else { return }
        let distance = pan.translation(in: pan.view).x
        if abs(distance) > 60 { turn(distance < 0) }
    }

    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
            guard let pan = gestureRecognizer as? UIPanGestureRecognizer else { return false }
            let velocity = pan.velocity(in: pan.view)
            return abs(velocity.x) > abs(velocity.y)
        }

        func gestureRecognizer(
            _ gestureRecognizer: UIGestureRecognizer, shouldBeRequiredToFailBy other: UIGestureRecognizer
        ) -> Bool {
            guard let scroll = other.view as? UIScrollView else { return false }
            return other === scroll.panGestureRecognizer
        }
    }
}

private struct SheenIf: ViewModifier {
    let on: Bool
    func body(content: Content) -> some View {
        if on { content.sheen(cornerRadius: 30) } else { content }
    }
}

// MARK: - This week

/// The newest days with photos as portrait tiles, titled by `HomeData.weekTitle`.
/// Tapping a day shows it in the fan above; tapping the day already shown does nothing.
struct ThisWeekRow: View {
    let data: HomeData
    private var week: [(day: Date, assets: [Asset])] { data.week }
    /// The day the fan shows.
    let selected: Date?
    let onPick: (Date) -> Void
    @Environment(Router.self) private var router
    @Environment(Session.self) private var session

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(data.weekTitle).sectionTitleStyle()
                    .contentTransition(.opacity)
                Spacer()
                Button {
                    router.push(.allPhotos)
                } label: {
                    HStack(spacing: 4) {
                        Text("All photos"); Image(systemName: "chevron.right").font(.caption.weight(.bold))
                    }
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(session.ambient.accent)
                    .frame(minHeight: 44)
                }
            }
            .padding(.horizontal, 20)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 10) {
                    ForEach(Array(week.enumerated()), id: \.element.day) { i, d in
                        tile(d, isOn: d.day == selected)
                            .rise(delay: 0.15 + Motion.stagger(i, step: 0.07))
                    }
                }
                .padding(.horizontal, 20)
                .padding(.vertical, 8)
            }
            .scrollClipDisabled()
            .padding(.vertical, -8)
        }
    }

    private func tile(_ d: (day: Date, assets: [Asset]), isOn: Bool) -> some View {
        let shape = RoundedRectangle(cornerRadius: 20, style: .continuous)
        return Button {
            if !isOn { onPick(d.day) }
        } label: {
            ZStack(alignment: .bottomLeading) {
                if let a = d.assets.first {
                    AssetImage(id: a.id, thumbhash: a.thumbhash, size: .thumbnail)
                        .frame(width: 84, height: 112)
                }
                LinearGradient(colors: [.clear, .black.opacity(0.55)], startPoint: .center, endPoint: .bottom)
                Text(LocalClock.string(d.day, data.weekShowsDates ? .dayMonth : .weekdayShort))
                    .font(.footnote.weight(.heavy))
                    .foregroundStyle(.white)
                    .photoTextShadow()
                    .padding(.leading, 9)
                    .padding(.bottom, 8)
                if d.assets.first?.isOnlyOnPhone == true {
                    NotUploadedIcon(size: 9).padding(6)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
                }
            }
            .frame(width: 84, height: 112)
            .clipShape(shape)
            .overlay(
                shape.strokeBorder(isOn ? session.ambient.accent : Color.white.opacity(0.18), lineWidth: isOn ? 2.5 : 1)
            )
            .shadow(color: isOn ? session.ambient.accent.opacity(0.55) : .clear, radius: 12, y: 4)
            .saturation(isOn ? 1 : 0.55)
            .opacity(isOn ? 1 : 0.7)
            .scaleEffect(isOn ? 1 : 0.94)
            .contentShape(shape)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(LocalClock.string(d.day, .weekdayDayMonth)), \(d.assets.count) items")
        .accessibilityAddTraits(isOn ? .isSelected : [])
        .accessibilityHint(isOn ? "" : "Shows this day above")
    }
}
