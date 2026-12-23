import SwiftUI
import MapKit

/// 5.5 Places + time.
struct PlacesView: View {
    @Environment(Session.self) private var session
    @Environment(Router.self) private var router
    @Environment(\.horizontalSizeClass) private var hSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var showPeoplePicker = false

    private var model: PlacesModel { session.places }

    var body: some View {
        @Bindable var model = model
        Group {
            if hSize == .regular {
                HStack(spacing: 0) {
                    ZStack(alignment: .bottom) {
                        mapLayer
                        overlays.padding(20)
                    }
                    ImpossibleDayView(initialCity: busiestCity, compact: true)
                        .frame(width: 380)
                        .background(Tokens.ground.opacity(0.7))
                }
            } else {
                ZStack(alignment: .bottom) {
                    mapLayer
                    overlays.padding(.horizontal, 14).padding(.bottom, 92)
                }
            }
        }
        .toolbar(.hidden, for: .navigationBar)
        .background(Tokens.ground)
        .sheet(isPresented: $showPeoplePicker) { WithPeopleSheet(model: model) }
        .task {
            session.library.ensureLoaded()
        }
        .onChange(of: session.library.revision, initial: true) {
            guard session.library.state == .ready else { return }
            model.startYear()
            model.fit(model.windowAssets.isEmpty ? model.yearAssets : model.windowAssets, animated: false)
            drawRoute()
        }
        .onChange(of: model.currentTrip?.id) {
            if let _ = model.currentTrip { model.fit(model.windowAssets); drawRoute() }
        }
        .onChange(of: model.year) { model.fit(model.currentTrip == nil ? model.yearAssets : model.windowAssets) }
        .onChange(of: model.tripKey, initial: true) { model.prepareTrips() }
        .onChange(of: model.tripPhotoIDs) {
            guard model.currentTrip != nil else { return }
            model.fit(model.windowAssets)
            drawRoute()
        }
    }

    private var busiestCity: String? {
        var counts: [String: Int] = [:]
        for a in model.windowAssets { if let c = a.city { counts[c, default: 0] += 1 } }
        return counts.max { $0.value < $1.value }?.key ?? session.library.cityCounts.first?.city
    }

    private func drawRoute() {
        model.routeProgress = reduceMotion ? 1 : 0
        guard !reduceMotion else { return }
        Task {
            let steps = 60
            for i in 1...steps {
                try? await Task.sleep(for: .milliseconds(30))
                model.routeProgress = Double(i) / Double(steps)
            }
        }
    }

    // MARK: Map

    private var mapLayer: some View {
        @Bindable var model = model
        let window = model.windowAssets
        let clusters = model.clusters(for: window)
        let busiest = clusters.max { $0.assets.count < $1.assets.count }
        let route = model.route
        let shown = Array(route.prefix(max(2, Int(Double(route.count) * model.routeProgress))))
        return Map(position: $model.position) {
            if shown.count > 1 {
                MapPolyline(coordinates: shown)
                    .stroke(session.ambient.accent, style: StrokeStyle(lineWidth: 4, lineCap: .round, lineJoin: .round))
            }
            ForEach(Array(clusters.enumerated()), id: \.element.id) { i, c in
                Annotation("", coordinate: c.coordinate, anchor: .center) {
                    if c.id == busiest?.id {
                        StackBubble(cluster: c) { router.openViewer(c.assets.reversed(), at: 0) }
                    } else {
                        ClusterPin(cluster: c, index: i) { router.openViewer(c.assets.reversed(), at: 0) }
                    }
                }
                .annotationTitles(.hidden)
            }
            if let home = session.library.home {
                Annotation("Home", coordinate: home.coordinate) {
                    Image(systemName: "house.fill").font(.caption.weight(.bold)).foregroundStyle(.white.opacity(0.7))
                        .padding(6).background(Circle().fill(Color.black.opacity(0.5)))
                }
                .annotationTitles(.hidden)
            }
        }
        .mapStyle(.standard(elevation: .realistic, emphasis: .muted, pointsOfInterest: .excludingAll))
        .colorScheme(.dark)
        .mapControls { MapCompass() }
        .onMapCameraChange(frequency: .onEnd) { ctx in
            model.visibleRegion = ctx.region
            if model.programmaticMove { model.programmaticMove = false; return }
            if model.isZoomedIntoRegion && model.regionExcludesHome && model.regionVisits.count > 1 {
                withAnimation(Motion.spring) { model.showVisits = true }
            } else {
                withAnimation(Motion.spring) { model.showVisits = false }
            }
        }
        .ignoresSafeArea()
        .overlay {
            if session.library.state != .ready {
                VStack(spacing: 10) {
                    ProgressView().tint(.white)
                    if case .loading(let p) = session.library.state {
                        Text("Reading your library · \(Int(p * 100))%").font(.footnote.weight(.semibold)).foregroundStyle(.white).tabular()
                    }
                }
                .padding(18).glass(cornerRadius: 20)
            }
        }
    }

    // MARK: Overlays

    private var overlays: some View {
        VStack(spacing: 12) {
            header
            Spacer()
            actions
            bottomPanel
        }
    }

    private var header: some View {
        HStack(alignment: .top) {
            VStack(alignment: .leading, spacing: 3) {
                if let t = model.currentTrip {
                    Text(t.name).titleStyle(48)
                    Text(t.label).font(.subheadline.weight(.semibold)).foregroundStyle(Tokens.textSecondary).tabular()
                } else {
                    Text("Places").titleStyle(50)
                    Text(LocalClock.string(model.value, .monthLongYear)).font(.subheadline.weight(.semibold)).foregroundStyle(Tokens.textSecondary)
                }
            }
            .padding(.horizontal, 16).padding(.vertical, 10)
            .glass(cornerRadius: 22, fill: 0.10)
            Spacer()
            if let h = model.homeDistance {
                HStack(spacing: 6) {
                    Image(systemName: "house.fill")
                    Text("Home · \(Self.distance(h.km, width: .abbreviated))").tabular()
                    Image(systemName: "arrow.up").rotationEffect(.degrees(h.bearing))
                }
                .font(.caption.weight(.bold))
                .foregroundStyle(.white.opacity(0.6))
                .padding(.horizontal, 12).frame(minHeight: 36)
                .glassCapsule(fill: 0.06)
                .accessibilityLabel("Home is \(Self.distance(h.km, width: .wide)) away")
            }
        }
    }

    /// Miles or kilometers, as the device's region uses them.
    private static func distance(_ km: Double, width: Measurement<UnitLength>.FormatStyle.UnitWidth) -> String {
        Measurement(value: km, unit: UnitLength.kilometers)
            .formatted(.measurement(width: width, usage: .road, numberFormatStyle: .number.precision(.fractionLength(0))))
    }

    private var actions: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                Button {
                    if let r = model.visibleRegion { router.push(.tipMap(PlaceRegion(r))) }
                } label: { Chip(text: "See every visit here (3D)", systemImage: "square.stack.3d.up") }
                .buttonStyle(.plain)
                if let city = busiestCity {
                    Button { router.push(.impossibleDay(city)) } label: { Chip(text: "One impossible day in \(city)", systemImage: "clock") }
                        .buttonStyle(.plain)
                }
            }
        }
        .frame(minHeight: 44)
    }

    @ViewBuilder private var bottomPanel: some View {
        @Bindable var model = model
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                Button { shiftYear(-1) } label: { Image(systemName: "chevron.left").frame(width: 32, height: 44) }
                    .disabled(model.years.first.map { model.year <= $0 } ?? true)
                    .accessibilityLabel("Previous year")
                VStack(alignment: .leading, spacing: 0) {
                    Text(verbatim: String(model.year)).font(.title3.weight(.heavy)).tabular()
                    Text("\(model.trips.count) trip\(model.trips.count == 1 ? "" : "s")").font(.caption.weight(.semibold)).foregroundStyle(Tokens.textSecondary)
                }
                Button { shiftYear(1) } label: { Image(systemName: "chevron.right").frame(width: 32, height: 44) }
                    .disabled(model.years.last.map { model.year >= $0 } ?? true)
                    .accessibilityLabel("Next year")
                Spacer()
                Button { showPeoplePicker = true } label: {
                    Chip(text: model.withPeople.isEmpty ? "With people" : "With \(model.withPeople.count)", systemImage: "person.2.fill", selected: !model.withPeople.isEmpty, accent: session.ambient.accent)
                }
                .buttonStyle(.plain)
            }
            .foregroundStyle(.white)

            if model.showVisits {
                VisitsChart(visits: model.regionVisits) { model.jump(to: $0) }
                    .transition(.opacity.combined(with: .move(edge: .bottom)))
            } else {
                TimeSlider(range: model.yearRange,
                           density: TimeSlider.weeklyDensity(model.yearAssets.map(\.localDate), range: model.yearRange),
                           value: $model.value,
                           marks: model.trips.map {
                               TimeSliderMark(id: $0.id.uuidString, start: max($0.start, model.yearRange.lowerBound),
                                              end: min($0.end.addingTimeInterval(86400), model.yearRange.upperBound),
                                              label: $0.name, highlighted: $0.id == model.currentTrip?.id)
                           },
                           isPlaying: $model.playing,
                           playDuration: 10,
                           onMarkTap: { m in if let t = model.trips.first(where: { $0.id.uuidString == m.id }) { model.show(t) } },
                           labelFormat: { LocalClock.string($0, .monthYear) })
            }
        }
        .padding(14)
        .glass(cornerRadius: 28, fill: 0.10)
    }

    private func shiftYear(_ d: Int) {
        let ys = model.years
        guard let i = ys.firstIndex(of: model.year), ys.indices.contains(i + d) else { return }
        model.year = ys[i + d]
        model.value = model.yearAssets.last?.localDate ?? model.yearRange.upperBound
        Haptics.tick()
    }
}

/// Cluster marker that pops in by capture order, with a ripple.
struct ClusterPin: View {
    let cluster: PlaceCluster
    let index: Int
    let onTap: () -> Void
    @Environment(Session.self) private var session
    @State private var shown = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Button(action: onTap) {
            ZStack {
                Ripple(color: session.ambient.accent, rings: 1, period: 2.4).frame(width: 46, height: 46)
                Circle().fill(session.ambient.accent).frame(width: cluster.assets.count > 1 ? 26 : 14)
                    .overlay(Circle().stroke(.white, lineWidth: 2))
                if cluster.assets.count > 1 {
                    Text("\(cluster.assets.count)").font(.system(size: 11, weight: .heavy)).foregroundStyle(.black).tabular()
                }
            }
            .frame(width: 46, height: 46)
        }
        .buttonStyle(.plain)
        .scaleEffect(shown ? 1 : 0.1)
        .opacity(shown ? 1 : 0)
        .onAppear {
            withAnimation(reduceMotion ? Motion.fade : .spring(response: 0.4, dampingFraction: 0.6).delay(min(2, Double(index) * 0.06))) { shown = true }
        }
        .accessibilityLabel("\(cluster.assets.count) photos here")
    }
}

/// Photo stack bubble at the busiest cluster; fans out with a count badge.
struct StackBubble: View {
    let cluster: PlaceCluster
    let onTap: () -> Void
    @State private var fanned = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Button(action: onTap) {
            ZStack(alignment: .topTrailing) {
                ZStack {
                    ForEach(Array(cluster.assets.suffix(3).enumerated()), id: \.element.id) { i, a in
                        AssetImage(id: a.id, thumbhash: a.thumbhash)
                            .frame(width: 58, height: 58)
                            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(.white, lineWidth: 2))
                            .rotationEffect(.degrees(fanned ? Double(i - 1) * 14 : 0), anchor: .bottom)
                            .offset(x: fanned ? CGFloat(i - 1) * 14 : 0)
                            .shadow(color: .black.opacity(0.4), radius: 6, y: 3)
                    }
                }
                Text("\(cluster.assets.count)")
                    .font(.system(size: 12, weight: .heavy)).foregroundStyle(.black).tabular()
                    .padding(.horizontal, 7).frame(minHeight: 22)
                    .background(Capsule().fill(.white))
                    .offset(x: 14, y: -10)
            }
            .frame(width: 100, height: 90)
        }
        .buttonStyle(.plain)
        .onAppear { withAnimation(reduceMotion ? Motion.fade : Motion.spring.delay(0.5)) { fanned = true } }
        .accessibilityLabel("\(cluster.assets.count) photos, the busiest spot. Opens them.")
    }
}

/// Every visit to the zoomed-in region across years; tap a bar to jump.
struct VisitsChart: View {
    let visits: [RegionVisit]
    let onTap: (RegionVisit) -> Void
    @Environment(Session.self) private var session

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Every visit here · \(visits.count)").capsLabel()
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(alignment: .bottom, spacing: 6) {
                    let maxN = max(1, visits.map(\.assets.count).max() ?? 1)
                    ForEach(visits) { v in
                        Button { onTap(v) } label: {
                            VStack(spacing: 4) {
                                RoundedRectangle(cornerRadius: 4, style: .continuous)
                                    .fill(Tokens.yearColor(v.year))
                                    .frame(width: 18, height: max(6, 44 * CGFloat(v.assets.count) / CGFloat(maxN)))
                                Text(verbatim: "'\(String(v.year).suffix(2))").font(.system(size: 9, weight: .bold)).foregroundStyle(Tokens.textSecondary)
                            }
                            .frame(minWidth: 24, minHeight: 60, alignment: .bottom)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Visit \(LocalClock.string(v.start, .dayMonthYear)), \(v.assets.count) photos")
                    }
                }
            }
        }
    }
}

struct WithPeopleSheet: View {
    let model: PlacesModel
    @Environment(Session.self) private var session
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Text("With people").font(.title2.weight(.heavy)).foregroundStyle(.white)
                Spacer()
                Button("Done") { dismiss(); Task { await model.applyPeopleFilter() } }.font(.headline).frame(minHeight: 44)
            }
            ScrollView {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 80), spacing: 12)], spacing: 14) {
                    ForEach(session.people.named.prefix(40)) { p in
                        let on = model.withPeople.contains(p.id)
                        Button {
                            if on { model.withPeople.remove(p.id) } else { model.withPeople.insert(p.id) }
                            Haptics.tick()
                        } label: {
                            VStack(spacing: 6) {
                                PersonAvatar(personId: p.id, size: 60)
                                    .overlay(Circle().strokeBorder(on ? session.ambient.accent : .clear, lineWidth: 3))
                                Text(p.displayName).font(.caption.weight(.semibold)).foregroundStyle(.white).lineLimit(1)
                            }
                        }
                        .buttonStyle(.plain)
                        .accessibilityAddTraits(on ? .isSelected : [])
                    }
                }
            }
            if !model.withPeople.isEmpty {
                Button("Clear") { model.withPeople = []; Task { await model.applyPeopleFilter() } }.foregroundStyle(Tokens.textSecondary).frame(minHeight: 44)
            }
        }
        .padding(20)
        .presentationDetents([.medium, .large])
        .presentationBackground(.ultraThinMaterial)
    }
}
