import SwiftUI

/// iPad Home hero variant (hidden Settings → Developer toggle). Each variant is a
/// self-contained view so the one not picked can be deleted cleanly.
enum HomeHeroStyle: String, CaseIterable, Identifiable {
    case pleats, fan
    var id: String { rawValue }
    var title: String { self == .pleats ? "Pleated days" : "Fanned stack" }
    static let storageKey = "dev.homeHeroStyle"
}

/// iPad Home: hero composition, cards, then the All photos grid below.
struct PadHomeView: View {
    @Environment(Session.self) private var session
    @Environment(Router.self) private var router
    @AppStorage(HomeHeroStyle.storageKey) private var styleRaw = HomeHeroStyle.pleats.rawValue
    @AppStorage("padHome.level") private var levelRaw = ZoomLevel.months.rawValue
    @State private var selection = SelectionModel()

    var body: some View {
        let data = HomeData(session.timeline)
        ZStack(alignment: .bottom) {
            TimelineGrid(store: session.timeline, levelRaw: $levelRaw, selection: selection, bottomInset: 40) {
                VStack(alignment: .leading, spacing: 24) {
                    HomeHeader(data: data).rise()
                    Group {
                        if HomeHeroStyle(rawValue: styleRaw) == .fan {
                            FanHeroVariant(data: data)
                        } else {
                            PleatsHeroVariant(data: data)
                        }
                    }
                    .frame(height: 440)
                    HStack(spacing: 14) {
                        PeopleCard().onTapGesture { router.go(.people) }
                        PlacesCard().onTapGesture { router.go(.places) }
                        PlayCard().onTapGesture { router.go(.play) }
                    }
                    .rise(delay: 0.15)
                    HStack(alignment: .firstTextBaseline) {
                        Text("All photos").titleStyle(34)
                        Spacer()
                        Button(selection.isSelecting ? "Done" : "Select") {
                            if selection.isSelecting { selection.done() } else { selection.isSelecting = true }
                        }
                        .buttonStyle(GlassPillStyle())
                        ZoomLevelPicker(levelRaw: $levelRaw)
                    }
                    .padding(.trailing, 40)
                }
                .padding(.top, 16)
            }
            if selection.isSelecting {
                SelectionBar(selection: selection).frame(maxWidth: 640).padding(.bottom, 16)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .animation(Motion.spring, value: selection.isSelecting)
        .background(AmbientBackground())
        .toolbar(.hidden, for: .navigationBar)
        .onChange(of: data.fan.first?.id, initial: true) {
            if let a = data.fan.first { session.ambient.focus(thumbhash: a.thumbhash, key: "home-\(a.id)") }
        }
        .task {
            if let b = session.timeline.buckets.first { await session.timeline.load(b) }
            if let b = session.timeline.buckets[safe: 1] { session.timeline.ensureLoaded(b) }
            try? await Task.sleep(for: .seconds(1.5))
            session.library.ensureLoaded()
        }
    }
}

// MARK: - Variant A: Pleated days

struct PleatsHeroVariant: View {
    let data: HomeData
    @Environment(Session.self) private var session
    @Environment(Router.self) private var router
    @State private var openDay: Date?

    var body: some View {
        HStack(spacing: 18) {
            if let hero = data.newest.first {
                Button { open(hero) } label: {
                    ZStack(alignment: .bottomLeading) {
                        AssetImage(id: hero.id, thumbhash: hero.thumbhash, size: .preview, progressive: true)
                            .clipShape(RoundedRectangle(cornerRadius: 32, style: .continuous))
                            .overlay(RoundedRectangle(cornerRadius: 32, style: .continuous).strokeBorder(Tokens.glassStroke, lineWidth: 1))
                        PhotoChip {
                            Text(LocalClock.clock(hero.localDate)).tabular()
                            Text("·")
                            Text("\(data.todayCount) new").tabular()
                        }
                        .padding(16)
                    }
                    .sheen(cornerRadius: 32)
                    .shadow(color: .black.opacity(0.4), radius: 24, y: 12)
                }
                .buttonStyle(.plain)
                .zoomSource(hero.id, nil)
                .frame(maxWidth: .infinity)
                .rise()
                .accessibilityLabel("Newest: \(hero.accessibilityLabel)")
            }
            ScrollView {
                VStack(spacing: 8) {
                    ForEach(Array(data.week.enumerated()), id: \.element.day) { i, d in
                        Pleat(day: d.day, assets: d.assets, isOpen: openDay == d.day) {
                            withAnimation(Motion.spring) { openDay = openDay == d.day ? nil : d.day }
                            Haptics.tick()
                        } onOpenAsset: { a in open(a) }
                        .rise(delay: 0.1 + Motion.stagger(i, step: 0.06))
                    }
                }
            }
            .scrollIndicators(.hidden)
            .frame(width: 340)
        }
    }

    private func open(_ a: Asset) {
        router.openViewer(a, in: session.timeline.loadedAssets, followsTimeline: true)
    }
}

/// One pleated day: thumbnails folded like an accordion; pressing it opens the
/// day and fans its photos.
struct Pleat: View {
    let day: Date
    let assets: [Asset]
    let isOpen: Bool
    let onToggle: () -> Void
    let onOpenAsset: (Asset) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Button(action: onToggle) {
                HStack(spacing: 10) {
                    VStack(alignment: .leading, spacing: 0) {
                        Text(LocalClock.string(day, .weekdayShort)).font(.headline.weight(.heavy)).foregroundStyle(.white)
                        Text("\(assets.count)").font(.caption.weight(.semibold)).foregroundStyle(Tokens.textSecondary).tabular()
                    }
                    .frame(width: 46, alignment: .leading)
                    HStack(spacing: 0) {
                        ForEach(Array(assets.prefix(7).enumerated()), id: \.element.id) { i, a in
                            AssetImage(id: a.id, thumbhash: a.thumbhash)
                                .frame(width: 38, height: 56)
                                .clipped()
                                .overlay(LinearGradient(colors: [.black.opacity(i % 2 == 0 ? 0 : 0.35), .clear], startPoint: .leading, endPoint: .trailing))
                                .rotation3DEffect(.degrees(isOpen ? 0 : (i % 2 == 0 ? 28 : -28)), axis: (x: 0, y: 1, z: 0), perspective: 0.5)
                        }
                    }
                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                    Spacer(minLength: 0)
                    Image(systemName: "chevron.down").font(.caption.weight(.bold)).foregroundStyle(Tokens.textTertiary)
                        .rotationEffect(.degrees(isOpen ? 180 : 0))
                }
                .padding(10)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("\(LocalClock.string(day, .weekdayDayMonth)), \(assets.count) items")
            .accessibilityHint(isOpen ? "Closes this day" : "Opens this day")

            if isOpen {
                ZStack {
                    ForEach(Array(assets.prefix(6).enumerated()), id: \.element.id) { i, a in
                        let mid = Double(min(6, assets.count) - 1) / 2
                        AssetTile(asset: a, size: 110, radius: 16, showBadges: false)
                            .shadow(color: .black.opacity(0.4), radius: 10, y: 6)
                            .rotationEffect(.degrees((Double(i) - mid) * 8), anchor: .bottom)
                            .offset(x: CGFloat(Double(i) - mid) * 40)
                            .onTapGesture { onOpenAsset(a) }
                            .transition(.scale(scale: 0.4, anchor: .top).combined(with: .opacity))
                    }
                }
                .frame(height: 150)
                .frame(maxWidth: .infinity)
            }
        }
        .glass(cornerRadius: 20, fill: isOpen ? 0.14 : 0.08)
    }
}

// MARK: - Variant B: Fanned stack

struct FanHeroVariant: View {
    let data: HomeData
    @Environment(Session.self) private var session
    @Environment(Router.self) private var router

    var body: some View {
        HStack(spacing: 24) {
            FanStackHero(assets: data.fan, todayCount: data.todayCount) { a in
                router.openViewer(a, in: session.timeline.loadedAssets, followsTimeline: true)
            }
            .frame(maxWidth: .infinity)
            .padding(.bottom, 40)
            VStack(alignment: .leading, spacing: 10) {
                Text("This week").font(.title3.weight(.heavy)).foregroundStyle(.white)
                ScrollView {
                    VStack(spacing: 10) {
                        ForEach(Array(data.week.enumerated()), id: \.element.day) { i, d in
                            Button {
                                if let a = d.assets.first { router.openViewer(a, in: session.timeline.loadedAssets, followsTimeline: true) }
                            } label: {
                                HStack(spacing: 12) {
                                    if let a = d.assets.first { AssetTile(asset: a, size: 64, radius: 14, showBadges: false) }
                                    VStack(alignment: .leading) {
                                        Text(LocalClock.string(d.day, .weekdayDayMonth)).font(.headline).foregroundStyle(.white)
                                        Text("\(d.assets.count) items").font(.caption).foregroundStyle(Tokens.textSecondary)
                                    }
                                    Spacer()
                                }
                                .padding(8)
                                .glass(cornerRadius: 20, fill: 0.08)
                            }
                            .buttonStyle(.plain)
                            .rise(delay: Motion.stagger(i, step: 0.06))
                        }
                    }
                }
                .scrollIndicators(.hidden)
            }
            .frame(width: 320)
        }
    }
}

