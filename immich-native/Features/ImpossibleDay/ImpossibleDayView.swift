import SwiftUI

/// Pure beat-building logic (testable).
nonisolated enum ImpossibleDayBuilder {
    /// One representative per 15-minute slot of the local clock, rotating through years.
    static func beats(_ assets: [Asset], slotMinutes: Int = 15) -> [Asset] {
        var slots: [Int: [Asset]] = [:]
        for a in assets { slots[LocalClock.minuteOfDay(a.localDate) / slotMinutes, default: []].append(a) }
        var usedYears: [Int: Int] = [:]
        return slots.keys.sorted().compactMap { k in
            let list = slots[k]!
            // Prefer the year used least so far, so the day mixes years.
            return list.min { a, b in
                let ya = usedYears[LocalClock.year(a.localDate), default: 0], yb = usedYears[LocalClock.year(b.localDate), default: 0]
                return ya != yb ? ya < yb : LocalClock.minuteOfDay(a.localDate) < LocalClock.minuteOfDay(b.localDate)
            }.map { a in
                usedYears[LocalClock.year(a.localDate), default: 0] += 1
                return a
            }
        }
        .sorted { LocalClock.minuteOfDay($0.localDate) < LocalClock.minuteOfDay($1.localDate) }
    }

    /// Per-hour counts by year.
    static func hourly(_ assets: [Asset]) -> [[Int: Int]] {
        var out = [[Int: Int]](repeating: [:], count: 24)
        for a in assets { out[LocalClock.hour(a.localDate)][LocalClock.year(a.localDate), default: 0] += 1 }
        return out
    }

    /// "Never photographed between 3 and 6 a.m." for the longest empty run of hours.
    static func emptyNote(_ hourly: [[Int: Int]]) -> String? {
        var best: (start: Int, len: Int) = (0, 0)
        var i = 0
        while i < 24 {
            if hourly[i].isEmpty {
                var j = i
                while j < 24 && hourly[j].isEmpty { j += 1 }
                if j - i > best.len { best = (i, j - i) }
                i = j
            } else { i += 1 }
        }
        guard best.len >= 1 else { return nil }
        func h(_ x: Int) -> String {
            let x = x % 24
            switch x {
            case 0: return "midnight"
            case 12: return "noon"
            default: return x < 12 ? "\(x) a.m." : "\(x - 12) p.m."
            }
        }
        if best.len == 1 { return "Never photographed between \(h(best.start)) and \(h(best.start + 1))" }
        return "Never photographed between \(h(best.start).replacingOccurrences(of: " a.m.", with: "").replacingOccurrences(of: " p.m.", with: "")) and \(h(best.start + best.len))"
    }

    static func photoLabel(_ asset: Asset, city: String?, tripName: String?) -> String {
        if let tripName { return tripName == city ? "trip" : tripName }
        return LocalClock.calendar.weekdaySymbols[LocalClock.calendar.component(.weekday, from: asset.localDate) - 1]
    }

    /// Sky colors for a minute of the day: night → dawn → noon → dusk → night.
    static func sky(minute: Int) -> (top: UInt32, bottom: UInt32) {
        let stops: [(Int, UInt32, UInt32)] = [
            (0, 0x050816, 0x0B1030), (300, 0x0B1030, 0x241A45), (360, 0x3A2A6B, 0xF08A5D),
            (450, 0x4A7BD0, 0xF6C28B), (720, 0x2F8FE0, 0x9FD3F5), (1020, 0x3C6FB8, 0xF2B26B),
            (1110, 0x4B2A6E, 0xF0675B), (1200, 0x141A3C, 0x4A2B5C), (1440, 0x050816, 0x0B1030),
        ]
        var i = 0
        while i + 1 < stops.count && stops[i + 1].0 <= minute { i += 1 }
        let a = stops[i], b = stops[min(i + 1, stops.count - 1)]
        let t = b.0 == a.0 ? 0 : Double(minute - a.0) / Double(b.0 - a.0)
        func mix(_ x: UInt32, _ y: UInt32) -> UInt32 {
            func ch(_ v: UInt32, _ s: UInt32) -> Double { Double((v >> s) & 0xFF) }
            let r = UInt32(ch(x, 16) + (ch(y, 16) - ch(x, 16)) * t), g = UInt32(ch(x, 8) + (ch(y, 8) - ch(x, 8)) * t), bl = UInt32(ch(x, 0) + (ch(y, 0) - ch(x, 0)) * t)
            return (r << 16) | (g << 8) | bl
        }
        return (mix(a.1, b.1), mix(a.2, b.2))
    }
}

/// 5.7 One impossible day — a city's photos ordered by local clock time,
/// each from whichever year it came from.
struct ImpossibleDayView: View {
    @Environment(Session.self) private var session
    @Environment(Router.self) private var router
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var city: String?
    @State private var assets: [Asset] = []
    @State private var beats: [Asset] = []
    @State private var index = 0
    @State private var playing = false
    @State private var loading = false
    @State private var tripNames: (key: TripKey, names: [String: String])?

    private struct TripKey: Equatable {
        let ready: Bool
        let revision: Int
        let removed: Set<String>
        let trips: [SavedTrip]
    }

    private var tripKey: TripKey {
        TripKey(ready: session.library.state == .ready, revision: session.library.revision,
                removed: session.actions.removedIDs, trips: session.trips.trips)
    }

    var body: some View {
        let beat = beats[safe: index]
        let minute = beat.map { LocalClock.minuteOfDay($0.localDate) } ?? 720
        let sky = ImpossibleDayBuilder.sky(minute: minute)
        ZStack {
            LinearGradient(colors: [Color(hex: sky.top), Color(hex: sky.bottom)], startPoint: .top, endPoint: .bottom)
                .animation(.easeInOut(duration: 1.2), value: minute)
                .ignoresSafeArea()
            VStack(alignment: .leading, spacing: 16) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("One impossible day").titleStyle(46).photoTextShadow()
                    Text(city.map { "24 hours of \($0), across every year" } ?? "Pick a city").font(.subheadline.weight(.semibold)).foregroundStyle(.white).photoTextShadow()
                }
                cityChips
                frame(beat)
                strip(minute: minute)
                controls
            }
            .padding(20)
            .padding(.bottom, 20)
        }
        .toolbarBackground(.hidden, for: .navigationBar)
        .task(id: tripKey) { [key = tripKey] in
            guard key.ready, !key.trips.isEmpty else { tripNames = nil; return }
            let library = await session.libraryForTrips()
            guard !Task.isCancelled else { return }
            let names = await TripStory.mapTripNames(for: key.trips, library: library)
            if !Task.isCancelled { tripNames = (key, names) }
        }
        .task(id: city) { await load() }
        .task(id: playing) { await play() }
        .onAppear {
            if city == nil { city = session.library.cityCounts.first?.city }
            session.library.ensureLoaded()
        }
        .onChange(of: session.library.revision) { if city == nil { city = session.library.cityCounts.first?.city } }
    }

    private var topCities: [String] {
        var list = session.library.cityCounts.prefix(10).map(\.city)
        if let city, !list.contains(city) { list.insert(city, at: 0) }
        if list.isEmpty { list = Array(session.search.cities.prefix(10)) }
        return list
    }

    private var cityChips: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(topCities, id: \.self) { c in
                    Button { city = c; Haptics.tick() } label: { Chip(text: c, systemImage: "mappin", selected: c == city, accent: session.ambient.accent) }
                        .buttonStyle(.plain)
                }
            }
        }
        .frame(minHeight: 44)
    }

    @ViewBuilder private func frame(_ beat: Asset?) -> some View {
        ZStack(alignment: .bottomLeading) {
            RoundedRectangle(cornerRadius: Tokens.radiusCard, style: .continuous).fill(Color.black.opacity(0.25))
            if let beat {
                AssetImage(id: beat.id, thumbhash: beat.thumbhash, size: .preview, progressive: true)
                    .id(beat.id)
                    .transition(.opacity)
                    .clipShape(RoundedRectangle(cornerRadius: Tokens.radiusCard, style: .continuous))
                    .onTapGesture { router.openViewer(beats, at: index) }
                VStack(alignment: .leading, spacing: 8) {
                    Text(LocalClock.clock(beat.localDate))
                        .font(.system(size: 72, weight: .heavy).monospacedDigit())
                        .tracking(-2)
                        .foregroundStyle(.white)
                        .photoTextShadow()
                        .contentTransition(.numericText())
                    PhotoChip {
                        Circle().fill(Tokens.yearColor(LocalClock.year(beat.localDate))).frame(width: 9, height: 9)
                        Text("\(LocalClock.string(beat.localDate, .dayMonthYear)) · \(label(beat))")
                    }
                }
                .padding(18)
                .accessibilityElement(children: .combine)
            } else if loading {
                ProgressView().tint(.white).frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                Text(city == nil ? "No cities with photos yet." : "No photos in \(city!).").foregroundStyle(.white.opacity(0.8)).frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .frame(maxHeight: .infinity)
        .overlay(RoundedRectangle(cornerRadius: Tokens.radiusCard, style: .continuous).strokeBorder(Color.white.opacity(0.2), lineWidth: 1))
        .animation(.easeInOut(duration: reduceMotion ? 0.2 : 0.7), value: beat?.id)
    }

    private func label(_ a: Asset) -> String {
        let name = tripNames.flatMap { $0.key == tripKey ? $0.names[a.id] : nil }
        return ImpossibleDayBuilder.photoLabel(a, city: city, tripName: name)
    }

    private func strip(minute: Int) -> some View {
        let hourly = ImpossibleDayBuilder.hourly(assets)
        return VStack(alignment: .leading, spacing: 6) {
            GeometryReader { g in
                let bw = g.size.width / 24
                let maxN = max(1, hourly.map { $0.values.reduce(0, +) }.max() ?? 1)
                ZStack(alignment: .bottomLeading) {
                    ForEach(0..<24, id: \.self) { h in
                        let counts = hourly[h]
                        let total = counts.values.reduce(0, +)
                        Group {
                            if total == 0 {
                                Hatch().stroke(Color.white.opacity(0.35), lineWidth: 1)
                                    .frame(width: bw - 2, height: 30)
                                    .clipShape(RoundedRectangle(cornerRadius: 3))
                            } else {
                                VStack(spacing: 0) {
                                    ForEach(counts.keys.sorted(), id: \.self) { y in
                                        Rectangle().fill(Tokens.yearColor(y))
                                            .frame(height: max(1, 40 * CGFloat(counts[y]!) / CGFloat(maxN)))
                                    }
                                }
                                .frame(width: bw - 2)
                                .clipShape(RoundedRectangle(cornerRadius: 3))
                            }
                        }
                        .offset(x: CGFloat(h) * bw + 1)
                    }
                    // Playhead
                    Capsule().fill(.white)
                        .frame(width: 3, height: 50)
                        .shadow(color: .white.opacity(0.8), radius: 4)
                        .offset(x: CGFloat(minute) / 1440 * g.size.width - 1.5)
                        .animation(Motion.snappy, value: minute)
                }
                .frame(height: 50, alignment: .bottom)
                .contentShape(Rectangle())
                .gesture(DragGesture(minimumDistance: 0).onChanged { v in
                    playing = false
                    let m = Int(max(0, min(1, v.location.x / g.size.width)) * 1440)
                    if let i = beats.indices.min(by: { abs(LocalClock.minuteOfDay(beats[$0].localDate) - m) < abs(LocalClock.minuteOfDay(beats[$1].localDate) - m) }), i != index {
                        index = i
                        Haptics.tick()
                    }
                })
            }
            .frame(height: 50)
            HStack {
                ForEach([0, 6, 12, 18], id: \.self) { h in
                    Text(String(format: "%02d:00", h)).font(.system(size: 10, weight: .semibold).monospacedDigit()).foregroundStyle(.white.opacity(0.75))
                    if h != 18 { Spacer() }
                }
                Spacer()
                Text("24:00").font(.system(size: 10, weight: .semibold).monospacedDigit()).foregroundStyle(.white.opacity(0.75))
            }
            if let note = ImpossibleDayBuilder.emptyNote(hourly), !assets.isEmpty {
                Text(note).font(.caption.weight(.semibold)).foregroundStyle(.white.opacity(0.85))
            }
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 20, style: .continuous).fill(Color.black.opacity(0.4)))
        .glass(cornerRadius: 20, fill: 0.04)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("24-hour strip")
        .accessibilityValue(beats[safe: index].map { LocalClock.clock($0.localDate) } ?? "")
        .accessibilityAdjustableAction { dir in
            index = min(max(0, index + (dir == .increment ? 1 : -1)), max(0, beats.count - 1))
        }
    }

    private var controls: some View {
        HStack(spacing: 14) {
            Button { playing.toggle(); Haptics.tap() } label: {
                Image(systemName: playing ? "pause.fill" : "play.fill").font(.title3.weight(.bold)).foregroundStyle(.black)
                    .frame(width: 52, height: 52).background(Circle().fill(.white))
            }
            .buttonStyle(.plain)
            .accessibilityLabel(playing ? "Pause" : "Play the day")
            VStack(alignment: .leading, spacing: 2) {
                Text("\(beats.count) moments · \(Set(beats.map { LocalClock.year($0.localDate) }).count) years").font(.subheadline.weight(.bold)).foregroundStyle(.white)
                Text("\(assets.count.formatted()) photos in \(city ?? "—")").font(.caption).foregroundStyle(.white.opacity(0.75))
            }
            Spacer()
        }
        .padding(10)
        .background(RoundedRectangle(cornerRadius: 32, style: .continuous).fill(Color.black.opacity(0.4)))
    }

    private func load() async {
        guard let city else { return }
        loading = true
        defer { loading = false }
        playing = false
        index = 0
        var list = session.library.assets.filter { $0.city == city }
        if list.isEmpty {
            var f = SearchFilterDTO()
            f.city = .init(eq: city)
            let dtos = (try? await session.client.metadataSearchAll(filter: f, order: SearchOrderDTO(field: "localDateTime", direction: "asc"), limit: 4000)) ?? []
            list = dtos.map(Asset.init(dto:))
            session.remember(list)
        }
        guard !Task.isCancelled else { return }
        assets = list
        beats = ImpossibleDayBuilder.beats(list)
        session.pipeline.prefetch(beats.prefix(4).map(\.id), .preview)
        if !reduceMotion { playing = true }
    }

    private func play() async {
        while playing && !Task.isCancelled {
            try? await Task.sleep(for: .seconds(2))
            guard playing, !beats.isEmpty else { return }
            withAnimation(.easeInOut(duration: 0.6)) { index = (index + 1) % beats.count }
            session.pipeline.prefetch([beats[safe: index + 1]?.id, beats[safe: index + 2]?.id].compactMap { $0 }, .preview)
        }
    }
}

/// Diagonal hatching for hours with no photos.
nonisolated struct Hatch: Shape {
    func path(in r: CGRect) -> Path {
        var p = Path()
        var x = -r.height
        while x < r.width {
            p.move(to: CGPoint(x: x, y: r.height))
            p.addLine(to: CGPoint(x: x + r.height, y: 0))
            x += 5
        }
        return p
    }
}
