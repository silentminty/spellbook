import SwiftUI

extension SavedDay {
    var dateTitle: String { savedAt.formatted(.dateTime.weekday(.wide).month(.wide).day()) }
    var title: String { name ?? dateTitle }

    func caption(_ named: [PersonInfo]) -> String {
        guard !people.isEmpty else { return "Everyone" }
        let names = people.compactMap { id in named.first { $0.id == id }?.displayName }
        let prefix = only ? "Only " : "With "
        if names.count != people.count || names.count > 2 {
            return prefix + (people.count == 1 ? "1 person" : "\(people.count) people")
        }
        return prefix + PeopleNames.joined(names)
    }
}

struct SavedDaysView: View {
    @Environment(Session.self) private var session
    @Environment(Router.self) private var router
    @Environment(\.accessibilityReduceMotion) private var reduced
    @State private var visible: Set<UUID> = []
    @State private var jumped: Int?

    @ScaledMetric(relativeTo: .largeTitle) private var titleSize = 46.0

    private var columns: Int { UIDevice.current.userInterfaceIdiom == .pad ? 2 : 1 }

    var body: some View {
        let days = session.trips.days
        let groups = SavedDay.byYear(days)
        let years = groups.keys.sorted(by: >)
        let current = jumped ?? years.first { year in
            groups[year]?.contains { visible.contains($0.id) } == true
        } ?? years.first
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 16) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("saved days").font(.system(size: titleSize, weight: .ultraLight)).accessibilityAddTraits(.isHeader)
                        Text(days.count == 1 ? "1 day that never happened" : "\(days.count) days that never happened")
                            .font(.subheadline.weight(.semibold)).foregroundStyle(.white.opacity(0.8))
                    }
                    ForEach(years, id: \.self) { year in
                        let group = groups[year] ?? []
                        Text(verbatim: String(year)).font(.title.weight(.ultraLight))
                            .padding(.top, 6).accessibilityAddTraits(.isHeader)
                            .id(year)
                        ForEach(Array(stride(from: 0, to: group.count, by: columns)), id: \.self) { start in
                            HStack(alignment: .top, spacing: 16) {
                                ForEach(group[start..<min(start + columns, group.count)]) { day in
                                    cell(day)
                                }
                                if start + columns > group.count {
                                    Color.clear.frame(maxWidth: .infinity, maxHeight: 1)
                                }
                            }
                            .id(group[start].id)
                        }
                    }
                }
                .scrollTargetLayout()
                .padding(.horizontal, 16).padding(.top, 12).padding(.bottom, 54)
            }
            .scrollIndicators(.hidden)
            .onScrollTargetVisibilityChange(idType: UUID.self, threshold: 0.1) { visible = Set($0) }
            .onScrollPhaseChange { _, phase in if phase == .interacting { jumped = nil } }
            .safeAreaInset(edge: .bottom) {
                HStack(spacing: 10) {
                    BackOrb()
                    yearBar(years, current: current, proxy: proxy)
                    TimelineOrb(label: "All photos") { router.push(.allPhotos) }
                }
                .padding(.horizontal, 16).padding(.bottom, 6)
                .background(alignment: .bottom) {
                    LinearGradient(stops: [.init(color: .clear, location: 0),
                                           .init(color: Color(hex: 0x140A18).opacity(0.92), location: 0.6)],
                                   startPoint: .top, endPoint: .bottom)
                        .padding(.top, -46).ignoresSafeArea(edges: .bottom).allowsHitTesting(false)
                }
            }
        }
        .foregroundStyle(.white)
        .background {
            LinearGradient(stops: [.init(color: Color(hex: 0x141A3C), location: 0),
                                   .init(color: Color(hex: 0x4B2A6E), location: 0.42),
                                   .init(color: Color(hex: 0x8A4358), location: 0.74),
                                   .init(color: Color(hex: 0x3A1F38), location: 1)],
                           startPoint: .top, endPoint: .bottom)
                .overlay(Color(hex: 0x050710).opacity(0.42)).ignoresSafeArea()
        }
        .toolbar(.hidden, for: .navigationBar)
        .task(id: [session.timeline.revision, session.library.revision]) { session.library.ensureLoaded() }
        .task { if !session.people.loaded { await session.people.ensureLoaded() } }
        .onChange(of: days.isEmpty && router.paths[.home]?.last == .savedDays, initial: true) { _, empty in
            if empty { router.pop(in: .home) }
        }
    }

    private func cell(_ day: SavedDay) -> some View {
        let count = day.photoIDs.count
        let subtitle = day.caption(session.people.named) + " · " + (count == 1 ? "1 photo" : "\(count) photos")
        return Button {
            Haptics.tick()
            router.push(.savedDay(day.id))
        } label: {
            VStack(spacing: 6) {
                DayStrip(ids: day.strip)
                ViewThatFits(in: .horizontal) {
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text(day.title).font(.callout.weight(.heavy))
                        Spacer(minLength: 0)
                        Text(subtitle).font(.caption.weight(.semibold)).foregroundStyle(.white.opacity(0.8))
                    }
                    .lineLimit(1)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(day.title).font(.callout.weight(.heavy))
                        Text(subtitle).font(.caption.weight(.semibold)).foregroundStyle(.white.opacity(0.8))
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .padding(.horizontal, 4)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(day.title), \(subtitle)")
        .accessibilityHint("Opens this saved day")
    }

    private func yearBar(_ years: [Int], current: Int?, proxy: ScrollViewProxy) -> some View {
        ScrollViewReader { bar in
            ScrollView(.horizontal) {
                HStack(spacing: 2) {
                    ForEach(years, id: \.self) { year in
                        let selected = current == year
                        Button {
                            jumped = year
                            withAnimation(reduced ? nil : Motion.snappy) { proxy.scrollTo(year, anchor: .top) }
                        } label: {
                            Text(verbatim: "’" + String(String(year).suffix(2)))
                                .font(.subheadline.bold()).monospacedDigit()
                                .foregroundStyle(selected ? Color(hex: 0x14101C) : .white)
                                .frame(minWidth: 64, minHeight: 44)
                                .background { if selected { Capsule().fill(.white) } }
                                .contentShape(Capsule())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(Text(verbatim: String(year)))
                        .accessibilityAddTraits(selected ? .isSelected : [])
                        .id(year)
                    }
                }
                .padding(.horizontal, 4)
            }
            .scrollIndicators(.hidden)
            .frame(maxWidth: CGFloat(years.count) * 66 + 8, minHeight: 48)
            .clipShape(Capsule()).barGlass(Capsule())
            .onChange(of: current) { _, year in
                withAnimation(reduced ? nil : Motion.snappy) { bar.scrollTo(year, anchor: .center) }
            }
        }
        .frame(maxWidth: .infinity)
    }
}

private struct DayStrip: View {
    let ids: [String]
    @Environment(Session.self) private var session
    @Environment(Router.self) private var router
    @Environment(\.scenePhase) private var phase
    @State private var visible = false
    @State private var images: [String: UIImage] = [:]

    var body: some View {
        let load = visible && phase == .active && router.paths[.home]?.last == .savedDays
            && router.section == .home && router.viewer == nil && !router.showSearch
        GeometryReader { geometry in
            let step = geometry.size.width / CGFloat(max(1, ids.count))
            let overlap = min(36, step)
            ZStack(alignment: .leading) {
                ForEach(Array(ids.enumerated()), id: \.element) { index, id in
                    let left = index == 0 ? 0 : overlap / 2
                    let right = index == ids.count - 1 ? 0 : overlap / 2
                    let width = step + left + right
                    if let image = images[id] {
                        Image(uiImage: image).resizable().scaledToFill()
                            .frame(width: width, height: 128).clipped()
                            .mask {
                                LinearGradient(stops: [.init(color: index == 0 ? .white : .clear, location: 0),
                                                       .init(color: .white, location: overlap / max(1, width))],
                                               startPoint: .leading, endPoint: .trailing)
                            }
                            .offset(x: CGFloat(index) * step - left)
                    }
                }
            }
            .frame(width: geometry.size.width, height: 128, alignment: .leading)
        }
        .frame(height: 128)
        .background(Color(hex: 0x111111))
        .clipShape(RoundedRectangle(cornerRadius: 22))
        .overlay(RoundedRectangle(cornerRadius: 22).strokeBorder(.white.opacity(0.2)))
        .shadow(color: .black.opacity(0.35), radius: 13, y: 12)
        .accessibilityHidden(true)
        // The lazy stack makes a strip just before it scrolls in, also behind the bottom bar.
        .onAppear { visible = true }
        .onDisappear { visible = false }
        .task(id: load ? ids : []) {
            guard load else {
                // Keep the pictures while a day opens on top; free them once scrolled away.
                if !visible { images = [:] }
                return
            }
            for id in ids where images[id] == nil {
                guard !Task.isCancelled else { return }
                let image = try? await session.pipeline.image(id, .thumbnail, maxPixel: 256)
                guard !Task.isCancelled else { return }
                images[id] = image
            }
        }
    }
}
