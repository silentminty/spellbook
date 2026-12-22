import SwiftUI

@Observable final class PeopleModel {
    var selected: [String] = []
    var assetsByPerson: [String: [Asset]] = [:]
    var together = true
    var value: Date = Date()
    var playing = false
    var scale: TimeScale = .years
    var loading = false
    var crops: [String: UIImage] = [:]   // "asset|person"

    private let session: Session
    init(session: Session) { self.session = session }

    func toggle(_ id: String) {
        if let i = selected.firstIndex(of: id) {
            if selected.count > 1 { selected.remove(at: i) }
        } else {
            if selected.count >= 3 { selected.removeFirst() }
            selected.append(id)
        }
        Haptics.tick()
        Task { await load() }
    }

    func focus(_ id: String) {
        selected = [id]
        Task { await load() }
    }

    func load() async {
        loading = true
        defer { loading = false }
        for id in selected where assetsByPerson[id] == nil {
            if let a = try? await session.people.assets(for: id) {
                assetsByPerson[id] = a
                session.remember(a)
            }
        }
        if let r = range, !(r.contains(value)) { value = r.upperBound }
    }

    var person: PersonInfo? { selected.first.flatMap { session.people.person($0) } }

    /// Assets for the current selection: one person, or Together (∩) / Any (∪).
    var combined: [Asset] {
        let lists = selected.compactMap { assetsByPerson[$0] }
        guard lists.count == selected.count, let first = lists.first else { return [] }
        if lists.count == 1 { return first }
        if together {
            var ids = Set(first.map(\.id))
            for l in lists.dropFirst() { ids.formIntersection(l.map(\.id)) }
            return first.filter { ids.contains($0.id) }
        }
        var seen = Set<String>()
        var out: [Asset] = []
        for l in lists { for a in l where !seen.contains(a.id) { seen.insert(a.id); out.append(a) } }
        return out.sorted { $0.localDate < $1.localDate }
    }

    var range: ClosedRange<Date>? {
        let all = selected.count == 1 ? (assetsByPerson[selected[0]] ?? []) : selected.flatMap { assetsByPerson[$0] ?? [] }
        guard let lo = all.map(\.localDate).min(), let hi = all.map(\.localDate).max(), lo < hi else { return nil }
        return LocalClock.startOfYear(lo)...hi
    }

    /// One representative per period (year, or month when zoomed in).
    var frames: [(period: Date, asset: Asset, count: Int)] {
        let list = combined
        var out: [(Date, Asset, Int)] = []
        for a in list {
            let p = scale == .years ? LocalClock.startOfYear(a.localDate) : LocalClock.startOfMonth(a.localDate)
            if let i = out.indices.last, out[i].0 == p { out[i].2 += 1 } else { out.append((p, a, 1)) }
        }
        return out.map { (period: $0.0, asset: $0.1, count: $0.2) }
    }

    var currentFrame: (period: Date, asset: Asset, count: Int)? {
        let f = frames
        return f.last { $0.period <= value } ?? f.first
    }

    /// Assets in the current slider period (year or month).
    var periodAssets: [Asset] {
        let start = scale == .years ? LocalClock.startOfYear(value) : LocalClock.startOfMonth(value)
        let end = LocalClock.calendar.date(byAdding: scale == .years ? .year : .month, value: 1, to: start)!
        return combined.filter { $0.localDate >= start && $0.localDate < end }
    }

    func crop(for asset: Asset, person: String) async -> UIImage? {
        let key = "\(asset.id)|\(person)"
        if let c = crops[key] { return c }
        let img = await FaceAligner.crop(assetId: asset.id, personId: person, client: session.client, pipeline: session.pipeline)
        if let img { crops[key] = img }
        return img
    }

    func prefetchCrops() {
        guard let pid = selected.first, selected.count == 1 else { return }
        let f = frames
        Task {
            for fr in f.prefix(40) where crops["\(fr.asset.id)|\(pid)"] == nil {
                _ = await crop(for: fr.asset, person: pid)
            }
        }
    }
}

/// 5.4 People over time.
struct PeopleView: View {
    var initialPerson: String? = nil
    @Environment(Session.self) private var session
    @Environment(Router.self) private var router
    @Environment(\.horizontalSizeClass) private var hSize
    @State private var model: PeopleModel?

    var body: some View {
        Group {
            if let model { content(model) } else { Color.clear }
        }
        .background(AmbientBackground())
        .toolbar(.hidden, for: .navigationBar)
        .task {
            if model == nil { model = PeopleModel(session: session) }
            await session.people.ensureLoaded()
            pickInitial()
        }
        .onChange(of: router.peopleFocus) { pickInitial() }
    }

    private func pickInitial() {
        guard let model else { return }
        if let f = router.peopleFocus ?? initialPerson {
            router.peopleFocus = nil
            model.focus(f)
        } else if model.selected.isEmpty, let first = session.people.ranked.first(where: { !$0.name.isEmpty }) ?? session.people.ranked.first {
            model.focus(first.id)
        }
    }

    @ViewBuilder
    private func content(_ model: PeopleModel) -> some View {
        if hSize == .regular {
            VStack(alignment: .leading, spacing: 18) {
                header
                PeoplePicker(model: model)
                HStack(alignment: .top, spacing: 20) {
                    stage(model).frame(maxWidth: .infinity, maxHeight: .infinity).glass(cornerRadius: Tokens.radiusCard, fill: 0.06)
                    PeriodGrid(model: model).frame(maxWidth: .infinity, maxHeight: .infinity).glass(cornerRadius: Tokens.radiusCard, fill: 0.06)
                }
                slider(model)
            }
            .padding(24)
        } else {
            VStack(alignment: .leading, spacing: 14) {
                header.padding(.horizontal, 20)
                PeoplePicker(model: model)
                Spacer(minLength: 0)
                stage(model)
                Spacer(minLength: 0)
                slider(model).padding(.horizontal, 16).padding(.bottom, 92)
            }
            .padding(.top, 8)
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("People over time").titleStyle(hSize == .regular ? 60 : 48)
            Text("Pick up to three people").font(.subheadline.weight(.medium)).foregroundStyle(Tokens.textSecondary)
        }
    }

    @ViewBuilder private func stage(_ model: PeopleModel) -> some View {
        if model.selected.count <= 1 {
            TimeLapsePortrait(model: model)
        } else {
            TogetherStage(model: model)
        }
    }

    @ViewBuilder private func slider(_ model: PeopleModel) -> some View {
        @Bindable var model = model
        if let r = model.range {
            TimeSlider(range: r, density: TimeSlider.monthlyDensity(model.combined.map(\.localDate), range: r),
                       value: $model.value, isPlaying: $model.playing,
                       playDuration: Double(max(1, LocalClock.year(r.upperBound) - LocalClock.year(r.lowerBound) + 1)) * 1.6,
                       onScaleChange: { s in model.scale = s == .years ? .years : .months })
                .padding(12)
                .glass(cornerRadius: 26, fill: 0.08)
        } else if model.loading {
            ProgressView().tint(.white).frame(maxWidth: .infinity, minHeight: 64)
        }
    }
}

struct PeoplePicker: View {
    let model: PeopleModel
    @Environment(Session.self) private var session

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 14) {
                ForEach(Array(session.people.ranked.prefix(40).enumerated()), id: \.element.id) { i, p in
                    let on = model.selected.contains(p.id)
                    Button { model.toggle(p.id) } label: {
                        VStack(spacing: 6) {
                            PersonAvatar(personId: p.id, size: 60)
                                .overlay(Circle().strokeBorder(on ? session.ambient.accent : Color.white.opacity(0.2), lineWidth: on ? 3 : 1))
                                .shadow(color: on ? session.ambient.accent.opacity(0.8) : .clear, radius: 10)
                                .overlay(alignment: .bottomTrailing) {
                                    if on {
                                        Image(systemName: "checkmark.circle.fill")
                                            .font(.system(size: 18))
                                            .symbolRenderingMode(.palette)
                                            .foregroundStyle(.black, session.ambient.accent)
                                            .background(Circle().fill(.black).padding(2))
                                            .transition(.scale.combined(with: .opacity))
                                    }
                                }
                            Text(p.displayName).font(.caption.weight(.semibold)).foregroundStyle(on ? .white : Tokens.textSecondary).lineLimit(1)
                        }
                        .frame(width: 70)
                        .animation(Motion.snappy, value: on)
                    }
                    .buttonStyle(.plain)
                    .rise(delay: Motion.stagger(i, step: 0.04))
                    .accessibilityLabel("\(p.displayName), \(p.assetCount) photos")
                    .accessibilityAddTraits(on ? .isSelected : [])
                }
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 10)
        }
    }
}

/// One person: a circular portrait crossfading one eye-aligned face per period.
struct TimeLapsePortrait: View {
    let model: PeopleModel
    @Environment(Session.self) private var session
    @Environment(Router.self) private var router
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var image: UIImage?
    @State private var shownKey: String?

    var body: some View {
        let frame = model.currentFrame
        let progress = model.range.map { r in min(1, max(0, model.value.timeIntervalSince(r.lowerBound) / r.upperBound.timeIntervalSince(r.lowerBound))) } ?? 0
        VStack(spacing: 18) {
            ZStack {
                // Dotted outer ring, rotating slowly.
                TimelineView(.animation(minimumInterval: 1.0 / 30, paused: reduceMotion)) { ctx in
                    Circle()
                        .stroke(Color.white.opacity(0.35), style: StrokeStyle(lineWidth: 2, lineCap: .round, dash: [1, 9]))
                        .frame(width: 270, height: 270)
                        .rotationEffect(.degrees(reduceMotion ? 0 : ctx.date.timeIntervalSinceReferenceDate * 6))
                }
                // Progress ring.
                Circle().stroke(Color.white.opacity(0.1), lineWidth: 4).frame(width: 244, height: 244)
                Circle()
                    .trim(from: 0, to: progress)
                    .stroke(session.ambient.accent, style: StrokeStyle(lineWidth: 4, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                    .frame(width: 244, height: 244)
                    .shadow(color: session.ambient.accent.opacity(0.8), radius: 8)
                ZStack {
                    Circle().fill(Color.white.opacity(0.06))
                    if let image {
                        Image(uiImage: image).resizable().scaledToFill()
                            .id(shownKey)
                            .transition(.opacity)
                    } else if let a = frame?.asset {
                        AssetImage(id: a.id, thumbhash: a.thumbhash)
                    }
                }
                .frame(width: 220, height: 220)
                .clipShape(Circle())
                .overlay(Circle().strokeBorder(Color.white.opacity(0.25), lineWidth: 1))
                .onTapGesture {
                    if let a = frame?.asset, let p = model.selected.first {
                        Task {
                            let faces = (try? await session.client.faces(assetId: a.id)) ?? []
                            let rect = faces.first { $0.person?.id == p }?.unitRect ?? CGRect(x: 0.38, y: 0.3, width: 0.24, height: 0.3)
                            router.openViewer(model.combined, at: model.combined.firstIndex(of: a) ?? 0, source: .face(personId: p, rect: rect))
                        }
                    }
                }
                .accessibilityLabel(label(frame))
                .accessibilityAddTraits(.isButton)
                .accessibilityHint("Opens this photo")
            }
            VStack(spacing: 4) {
                Text(title(frame)).font(.title2.weight(.heavy)).foregroundStyle(.white).tabular()
                if let f = frame {
                    Text("\(model.scale == .years ? String(LocalClock.year(f.period)) : LocalClock.string(f.period, .monthYear)) · \(f.count) photo\(f.count == 1 ? "" : "s")")
                        .font(.subheadline.weight(.medium)).foregroundStyle(Tokens.textSecondary).tabular()
                } else if model.loading {
                    Text("Gathering photos…").font(.subheadline).foregroundStyle(Tokens.textSecondary)
                }
            }
        }
        .frame(maxWidth: .infinity)
        .task(id: frame.map { "\($0.asset.id)|\(model.selected.first ?? "")" }) {
            guard let f = frame, let pid = model.selected.first else { return }
            let key = "\(f.asset.id)|\(pid)"
            if let img = await model.crop(for: f.asset, person: pid) {
                withAnimation(.easeInOut(duration: reduceMotion ? 0.15 : 0.45)) { image = img; shownKey = key }
            }
        }
        .onChange(of: model.frames.count) { model.prefetchCrops() }
    }

    private func title(_ f: (period: Date, asset: Asset, count: Int)?) -> String {
        guard let p = model.person else { return " " }
        if let f, let age = AgeCalculator.label(birthDate: p.birthDate, at: f.asset.localDate) { return "\(p.displayName) · \(age)" }
        return p.displayName
    }

    private func label(_ f: (period: Date, asset: Asset, count: Int)?) -> String {
        guard let f else { return title(nil) }
        return "\(title(f)), \(LocalClock.string(f.asset.localDate, .dayMonthYear))"
    }
}

/// Two or three people: overlapping translucent circles that breathe, shared count, Together / Any.
struct TogetherStage: View {
    let model: PeopleModel
    @Environment(Session.self) private var session
    @Environment(Router.self) private var router
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        @Bindable var model = model
        let count = model.combined.count
        VStack(spacing: 22) {
            TimelineView(.animation(minimumInterval: 1.0 / 30, paused: reduceMotion)) { ctx in
                let t = reduceMotion ? 0 : ctx.date.timeIntervalSinceReferenceDate
                let n = model.selected.count
                ZStack {
                    ForEach(Array(model.selected.enumerated()), id: \.element) { i, pid in
                        let angle = Double(i) / Double(n) * 2 * .pi - .pi / 2
                        let breathe = 1 + 0.04 * sin(t * 1.3 + Double(i))
                        let spread: CGFloat = model.together ? 46 : 70
                        PersonAvatar(personId: pid, size: 150)
                            .opacity(0.82)
                            .overlay(Circle().strokeBorder(Tokens.yearColors[i].opacity(0.9), lineWidth: 2))
                            .scaleEffect(breathe)
                            .offset(x: cos(angle) * spread, y: sin(angle) * spread)
                            .blendMode(.screen)
                    }
                }
                .frame(height: 280)
                .animation(Motion.spring, value: model.together)
            }
            Button {
                let ids = model.combined.map(\.id)
                router.push(.assetGrid(title: model.together ? "Together" : "Any of them", ids: ids))
            } label: {
                VStack(spacing: 2) {
                    Text("\(count.formatted())").font(.system(size: 44, weight: .heavy)).foregroundStyle(.white).tabular()
                        .contentTransition(.numericText())
                    Text(model.together ? "photos together" : "photos with any of them").font(.subheadline.weight(.medium)).foregroundStyle(Tokens.textSecondary)
                    if !model.periodAssets.isEmpty {
                        Text("\(model.periodAssets.count) in \(LocalClock.year(model.value))").font(.caption.weight(.semibold)).foregroundStyle(session.ambient.accent)
                    }
                }
            }
            .buttonStyle(.plain)
            .accessibilityHint("Shows these photos")
            Picker("Mode", selection: $model.together) {
                Text("Together").tag(true)
                Text("Any of them").tag(false)
            }
            .pickerStyle(.segmented)
            .frame(width: 260)
            .animation(Motion.spring, value: count)
        }
        .frame(maxWidth: .infinity)
    }
}

/// iPad right panel: photos for the current slider position.
struct PeriodGrid: View {
    let model: PeopleModel
    @Environment(Router.self) private var router

    var body: some View {
        let items = model.periodAssets
        VStack(alignment: .leading, spacing: 10) {
            Text(model.scale == .years ? String(LocalClock.year(model.value)) : LocalClock.string(model.value, .monthYear))
                .font(.title2.weight(.heavy)).foregroundStyle(.white).tabular()
            Text("\(items.count) photos").font(.label).foregroundStyle(Tokens.textSecondary)
            GeometryReader { g in
                let cols = 4
                let tile = floor((g.size.width - CGFloat(cols - 1) * 6) / CGFloat(cols))
                ScrollView {
                    LazyVGrid(columns: Array(repeating: GridItem(.fixed(tile), spacing: 6), count: cols), spacing: 6) {
                        ForEach(Array(items.enumerated()), id: \.element.id) { i, a in
                            AssetTile(asset: a, size: tile, radius: 12)
                                .onTapGesture { router.openViewer(items, at: i) }
                        }
                    }
                }
            }
        }
        .padding(18)
    }
}
