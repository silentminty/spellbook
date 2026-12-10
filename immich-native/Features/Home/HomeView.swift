import SwiftUI

/// Data the Home screen derives from the newest buckets.
@MainActor struct HomeData {
    let newest: [Asset]          // newest first
    let fan: [Asset]
    let todayCount: Int
    let week: [(day: Date, assets: [Asset])]

    init(_ store: TimelineStore) {
        let loaded = Array(store.buckets.prefix(2).flatMap { $0.assets ?? [] })
        newest = loaded
        fan = Array(loaded.prefix(4))
        if let first = loaded.first {
            let key = LocalClock.dayKey(first.localDate)
            todayCount = loaded.prefix { LocalClock.dayKey($0.localDate) == key }.count
            let start = LocalClock.calendar.date(byAdding: .day, value: -7, to: LocalClock.startOfDay(first.localDate))!
            var days: [(Date, [Asset])] = []
            for a in loaded where a.localDate >= start {
                let d = LocalClock.startOfDay(a.localDate)
                if let i = days.firstIndex(where: { $0.0 == d }) { days[i].1.append(a) } else { days.append((d, [a])) }
            }
            week = days.map { (day: $0.0, assets: $0.1) }
        } else {
            todayCount = 0
            week = []
        }
    }
}

/// 5.2 Home — recent photos.
struct HomeView: View {
    @Environment(Session.self) private var session
    @Environment(Router.self) private var router
    @Environment(AppModel.self) private var app
    @Environment(\.horizontalSizeClass) private var hSize
    @State private var pulled = false

    var body: some View {
        if hSize == .regular { PadHomeView() } else { phone }
    }

    private var phone: some View {
        let data = HomeData(session.timeline)
        return ScrollView {
            VStack(alignment: .leading, spacing: 26) {
                    HomeHeader(data: data).padding(.horizontal, 20).rise()
                    FanStackHero(assets: data.fan, todayCount: data.todayCount) { a in
                        router.openViewer(a, in: session.timeline.loadedAssets, followsTimeline: true)
                    }
                    .frame(height: 400)
                    .padding(.horizontal, 20)
                    ThisWeekRow(week: data.week).rise(delay: 0.12)
                    HomeCards().padding(.horizontal, 20).rise(delay: 0.2)
                }
                .padding(.top, 8)
                .padding(.bottom, 130)
        }
        .scrollIndicators(.hidden)
        .onScrollGeometryChange(for: Bool.self) { g in g.contentOffset.y < -(g.contentInsets.top + 90) } action: { _, isPulled in
            if isPulled, !pulled { pulled = true; Haptics.tap(); router.openSearch() } else if !isPulled { pulled = false }
        }
        .background(AmbientBackground())
        .toolbar(.hidden, for: .navigationBar)
        .onChange(of: data.fan.first?.id, initial: true) {
            if let a = data.fan.first { session.ambient.focus(thumbhash: a.thumbhash, key: "home-\(a.id)") }
        }
        .task {
            if let b = session.timeline.buckets.first { await session.timeline.load(b) }
            if let b = session.timeline.buckets[safe: 1] { session.timeline.ensureLoaded(b) }
            if let fan = Optional(HomeData(session.timeline).fan) { session.pipeline.prefetch(fan.map(\.id), .preview) }
            try? await Task.sleep(for: .seconds(1.5))
            session.library.ensureLoaded()
        }
        .onChange(of: session.timeline.buckets.first?.id) {
            if let b = session.timeline.buckets.first { session.timeline.ensureLoaded(b) }
        }
    }
}

struct HomeHeader: View {
    let data: HomeData
    @Environment(Session.self) private var session
    @Environment(Router.self) private var router
    @Environment(AppModel.self) private var app

    var body: some View {
        HStack(alignment: .top) {
            VStack(alignment: .leading, spacing: 4) {
                Text(kicker).capsLabel().tabular()
                Text(title).titleStyle(44)
            }
            Spacer()
            AccountMenu()
        }
    }

    private var kicker: String {
        guard let a = data.newest.first else { return session.timeline.isLoadingList ? "Loading" : " " }
        var parts = [LocalClock.string(a.localDate, .weekdayShort), LocalClock.string(a.localDate, .dayMonth)]
        if let c = a.city { parts.append(c) }
        return parts.joined(separator: " · ")
    }

    private var title: String {
        guard let a = data.newest.first else { return "Today" }
        let todayLocal = LocalClock.local(fromUTC: Date(), offsetHours: a.localOffsetHours)
        let days = LocalClock.calendar.dateComponents([.day], from: LocalClock.startOfDay(a.localDate), to: LocalClock.startOfDay(todayLocal)).day ?? 0
        switch days {
        case ...0: return "Today"
        case 1: return "Yesterday"
        case 2..<7: return LocalClock.string(a.localDate, .weekdayShort)
        default: return LocalClock.string(a.localDate, .dayMonth)
        }
    }
}

/// Account button: server, Trash, Settings, sign out.
struct AccountMenu: View {
    @Environment(Session.self) private var session
    @Environment(Router.self) private var router
    @Environment(AppModel.self) private var app

    var body: some View {
        Menu {
            Section(session.user.map { "\($0.name) · \(session.serverName)" } ?? session.serverName) {
                if let v = session.version { Text("Immich \(v.display)") }
            }
            Button { router.push(.trash) } label: { Label("Trash", systemImage: "trash") }
            Button { router.push(.settings) } label: { Label("Settings", systemImage: "gearshape") }
            Divider()
            Button(role: .destructive) { app.signOut() } label: { Label("Sign out", systemImage: "rectangle.portrait.and.arrow.right") }
        } label: {
            ZStack {
                Circle().fill(session.ambient.accent.opacity(0.85))
                Text(String((session.user?.name ?? "?").prefix(1)).uppercased()).font(.headline.weight(.heavy)).foregroundStyle(.black)
            }
            .frame(width: 44, height: 44)
            .overlay(Circle().strokeBorder(Color.white.opacity(0.3), lineWidth: 1))
        }
        .accessibilityLabel("Account")
    }
}

// MARK: - Hero: 3D fanned stack

struct FanStackHero: View {
    let assets: [Asset]
    let todayCount: Int
    let onOpen: (Asset) -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(Session.self) private var session
    @State private var front = 0
    @State private var drag: CGFloat = 0

    var body: some View {
        GeometryReader { g in
            let w = min(g.size.width * 0.78, 340), h = g.size.height - 50
            ZStack {
                ForEach(Array(order.enumerated().reversed()), id: \.element.id) { depth, a in
                    card(a, depth: depth, w: w, h: h)
                }
            }
            .offset(x: -CGFloat(max(0, min(3, assets.count - 1))) * 13)
            .frame(width: g.size.width, height: h)
            .overlay(alignment: .bottom) { caption.offset(y: 40) }
        }
        .gesture(
            DragGesture(minimumDistance: 12)
                .onChanged { v in drag = v.translation.width }
                .onEnded { v in
                    if abs(v.translation.width) > 60, assets.count > 1 {
                        withAnimation(reduceMotion ? Motion.fade : Motion.spring) {
                            front = (front + (v.translation.width < 0 ? 1 : assets.count - 1)) % assets.count
                            drag = 0
                        }
                        Haptics.tick()
                    } else {
                        withAnimation(Motion.spring) { drag = 0 }
                    }
                }
        )
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(order.first.map { "Newest: \($0.accessibilityLabel)" } ?? "No photos yet")
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { if let a = order.first { onOpen(a) } }
        .accessibilityAction(named: "Next photo") { front = (front + 1) % max(1, assets.count) }
    }

    private var order: [Asset] {
        guard !assets.isEmpty else { return [] }
        return (0..<assets.count).map { assets[(front + $0) % assets.count] }
    }

    @ViewBuilder
    private func card(_ a: Asset, depth: Int, w: CGFloat, h: CGFloat) -> some View {
        let d = CGFloat(depth)
        let isFront = depth == 0
        AssetImage(id: a.id, thumbhash: a.thumbhash, size: isFront ? .preview : .thumbnail, progressive: true)
            .frame(width: w, height: h)
            .clipShape(RoundedRectangle(cornerRadius: 30, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 30, style: .continuous).strokeBorder(Color.white.opacity(0.25), lineWidth: 1))
            .modifier(SheenIf(on: isFront))
            .shadow(color: .black.opacity(0.45), radius: 24, y: 14)
            .rotation3DEffect(.degrees(Double(isFront ? drag / 12 : -d * 9)), axis: (x: 0, y: 1, z: 0), perspective: 0.6)
            .rotationEffect(.degrees(Double(d) * (depth % 2 == 0 ? 4 : -4)))
            .offset(x: (isFront ? drag : 0) + d * 26, y: -d * 14)
            .scaleEffect(1 - d * 0.06)
            .opacity(depth > 3 ? 0 : 1 - Double(d) * 0.12)
            .bob(amplitude: isFront ? 6 : 9, period: 3.6 + Double(depth) * 0.5, phase: Double(depth) * 0.27)
            .zIndex(Double(10 - depth))
            .onTapGesture { if isFront { onOpen(a) } else { withAnimation(Motion.spring) { front = (front + depth) % assets.count } } }
            .zoomSource(a.id, nil)
            .transition(.opacity.combined(with: .scale(scale: 0.9)))
    }

    @ViewBuilder private var caption: some View {
        if let a = order.first {
            PhotoChip {
                if a.isVideo, let d = a.durationMs {
                    Image(systemName: "play.fill").font(.caption2)
                    Text(LocalClock.duration(ms: d)).tabular()
                    Text("·")
                }
                Text(LocalClock.clock(a.localDate)).tabular()
                Text("·")
                Text("\(todayCount) new").tabular()
            }
            .accessibilityHidden(true)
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

struct ThisWeekRow: View {
    let week: [(day: Date, assets: [Asset])]
    @Environment(Router.self) private var router
    @Environment(Session.self) private var session

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("This week").font(.title3.weight(.heavy)).foregroundStyle(.white)
                Spacer()
                Button { router.go(.allPhotos) } label: {
                    HStack(spacing: 4) { Text("All photos"); Image(systemName: "chevron.right").font(.caption.weight(.bold)) }
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(session.ambient.accent)
                        .frame(minHeight: 44)
                }
            }
            .padding(.horizontal, 20)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 12) {
                    ForEach(Array(week.enumerated()), id: \.element.day) { i, d in
                        Button {
                            if let first = d.assets.first { router.openViewer(first, in: session.timeline.loadedAssets, followsTimeline: true) }
                        } label: {
                            ZStack(alignment: .bottomLeading) {
                                if let a = d.assets.first {
                                    AssetTile(asset: a, size: 112, radius: 22, showBadges: false)
                                }
                                LinearGradient(colors: [.clear, .black.opacity(0.6)], startPoint: .center, endPoint: .bottom)
                                    .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
                                VStack(alignment: .leading, spacing: 0) {
                                    Text(LocalClock.string(d.day, .weekdayShort)).font(.headline.weight(.heavy))
                                    Text("\(d.assets.count)").font(.caption.weight(.semibold)).opacity(0.85).tabular()
                                }
                                .foregroundStyle(.white)
                                .padding(10)
                            }
                            .frame(width: 112, height: 112)
                        }
                        .buttonStyle(.plain)
                        .rise(delay: 0.15 + Motion.stagger(i, step: 0.07))
                        .accessibilityLabel("\(LocalClock.string(d.day, .weekdayDayMonth)), \(d.assets.count) items")
                    }
                }
                .padding(.horizontal, 20)
            }
        }
    }
}

// MARK: - Cards

struct HomeCards: View {
    @Environment(Router.self) private var router
    var body: some View {
        VStack(spacing: 14) {
            PeopleCard().onTapGesture { router.go(.people) }
            PlacesCard().onTapGesture { router.go(.places) }
            PlayCard().onTapGesture { router.push(.play) }
        }
    }
}

private struct CardShell<Content: View>: View {
    let title: String
    let subtitle: String
    let label: String
    @ViewBuilder var content: Content

    @Environment(\.horizontalSizeClass) private var hSize

    var body: some View {
        let layout = hSize == .regular ? AnyLayout(VStackLayout(alignment: .leading, spacing: 14)) : AnyLayout(HStackLayout(spacing: 16))
        layout {
            if hSize == .regular { content.frame(maxWidth: .infinity).frame(height: 104) }
            VStack(alignment: .leading, spacing: 6) {
                Text(title).font(.title3.weight(.heavy)).tracking(-0.5).foregroundStyle(.white).lineLimit(1).minimumScaleFactor(0.8)
                Text(subtitle).font(.subheadline).foregroundStyle(Tokens.textSecondary).lineLimit(2)
            }
            if hSize != .regular {
                Spacer(minLength: 0)
                content.frame(width: 140, height: 104)
            }
        }
        .padding(18)
        .frame(minHeight: 140)
        .glass(cornerRadius: Tokens.radiusCard)
        .contentShape(RoundedRectangle(cornerRadius: Tokens.radiusCard))
        .accessibilityElement(children: .combine)
        .accessibilityLabel(label)
        .accessibilityAddTraits(.isButton)
        .hoverEffect(.lift)
    }
}

struct PeopleCard: View {
    @Environment(Session.self) private var session
    var body: some View {
        let top = session.people.top4
        CardShell(title: "People over time", subtitle: top.isEmpty ? "Watch faces change across the years" : top.map(\.displayName).prefix(3).joined(separator: ", "), label: "People over time") {
            ZStack {
                ForEach(Array(top.enumerated()), id: \.element.id) { i, p in
                    PersonAvatar(personId: p.id, size: 58)
                        .overlay(Circle().strokeBorder(Color.white.opacity(0.35), lineWidth: 1.5))
                        .offset(x: CGFloat(i) * 26 - 39, y: i % 2 == 0 ? -10 : 12)
                        .bob(amplitude: 6, period: 3.2 + Double(i) * 0.4, phase: Double(i) * 0.3)
                        .zIndex(Double(4 - i))
                }
            }
        }
    }
}

struct PlacesCard: View {
    @Environment(Session.self) private var session
    @State private var drawn: CGFloat = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let trip = session.library.lastTrip
        CardShell(title: "Places + time", subtitle: trip.map { "\($0.name) · \($0.label)" } ?? "Your trips, drawn as you took them", label: "Places and time") {
            GeometryReader { g in
                let pts = routePoints(trip, in: g.size)
                ZStack {
                    Path { p in
                        guard let f = pts.first else { return }
                        p.move(to: f)
                        for q in pts.dropFirst() { p.addLine(to: q) }
                    }
                    .trim(from: 0, to: drawn)
                    .stroke(session.ambient.accent, style: StrokeStyle(lineWidth: 3, lineCap: .round, lineJoin: .round))
                    .shadow(color: session.ambient.accent.opacity(0.7), radius: 6)
                    if let last = pts.last {
                        Circle().fill(session.ambient.accent).frame(width: 12, height: 12)
                            .overlay(Circle().stroke(.white, lineWidth: 2))
                            .pulse(color: session.ambient.accent)
                            .position(last)
                    }
                }
            }
            .onAppear {
                drawn = reduceMotion ? 1 : 0
                withAnimation(.easeInOut(duration: 2.2).delay(0.3)) { drawn = 1 }
            }
        }
    }

    private func routePoints(_ trip: Trip?, in size: CGSize) -> [CGPoint] {
        var coords: [GeoPoint] = []
        if let trip {
            let assets = session.library.assets(ids: Array(trip.assetIDs.prefix(400))).reversed()
            coords = assets.compactMap { a in a.latitude.flatMap { lat in a.longitude.map { GeoPoint(lat: lat, lon: $0) } } }
        }
        if coords.count < 2 {
            // A decorative loop until trips are known.
            return (0..<24).map { i in
                let t = Double(i) / 23 * .pi * 1.6
                return CGPoint(x: size.width * (0.15 + 0.7 * Double(i) / 23), y: size.height * (0.5 + 0.3 * sin(t)))
            }
        }
        // Thin to ≤ 40 points, normalise into the card.
        let step = max(1, coords.count / 40)
        let thinned = stride(from: 0, to: coords.count, by: step).map { coords[$0] }
        let minLat = thinned.map(\.lat).min()!, maxLat = thinned.map(\.lat).max()!
        let minLon = thinned.map(\.lon).min()!, maxLon = thinned.map(\.lon).max()!
        let sx = max(1e-6, maxLon - minLon), sy = max(1e-6, maxLat - minLat)
        return thinned.map { c in
            CGPoint(x: 10 + (size.width - 20) * (c.lon - minLon) / sx, y: 10 + (size.height - 20) * (1 - (c.lat - minLat) / sy))
        }
    }
}

struct PlayCard: View {
    @Environment(Session.self) private var session
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    var body: some View {
        CardShell(title: "Play your library", subtitle: "Every video is a key. Tap two for a chord.", label: "Play your library") {
            TimelineView(.animation(minimumInterval: 1.0 / 20, paused: reduceMotion)) { ctx in
                let t = ctx.date.timeIntervalSinceReferenceDate
                LazyVGrid(columns: Array(repeating: GridItem(.fixed(38), spacing: 6), count: 3), spacing: 6) {
                    ForEach(0..<6, id: \.self) { i in
                        let glow = max(0, sin(t * 1.7 + Double(i) * 1.3))
                        RoundedRectangle(cornerRadius: 9, style: .continuous)
                            .fill(session.ambient.colors[safe: i % 3]?.opacity(0.35 + 0.5 * glow) ?? .white)
                            .frame(width: 38, height: 44)
                            .shadow(color: (session.ambient.colors[safe: i % 3] ?? .white).opacity(glow * 0.8), radius: 8)
                    }
                }
            }
        }
    }
}
