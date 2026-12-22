import SwiftUI
import MapKit

/// A frequently photographed spot in the region, with per-year asset lists.
struct TipSpot: Identifiable {
    let id: Int
    let x: Double        // −1…1 east
    let z: Double        // −1…1 north
    var name: String
    let byYear: [Int: [Asset]]
    let color: Color
    var years: [Int] { byYear.keys.sorted() }
    var yearsLabel: String {
        guard let a = years.first, let b = years.last else { return "" }
        if a == b { return String(a) }
        let now = LocalClock.year(Date())
        return b >= now - 1 ? "\(a)–" : "\(a)–\(String(b).suffix(2))"
    }
}

/// Fixed-camera 2.5D projection shared by drawing and hit-testing.
struct TipProjector {
    let size: CGSize
    let tilt: Double     // 0 flat … 1 on its side
    var theta: Double { tilt * 82 * .pi / 180 }
    var scale: CGFloat { min(size.width, size.height) * 0.36 }
    var center: CGPoint { CGPoint(x: size.width / 2, y: size.height * (0.5 + 0.18 * tilt)) }

    /// World: x east, z north (both −1…1), h height (0…~1.6).
    func project(x: Double, z: Double, h: Double) -> (CGPoint, Double) {
        let sy = z * cos(theta) + h * sin(theta)
        let depth = z * sin(theta) - h * cos(theta) * 0.2
        let p = 1 / (1 + max(-0.6, depth) * 0.35)
        return (CGPoint(x: center.x + CGFloat(x * p) * scale, y: center.y - CGFloat(sy * p) * scale), depth)
    }

    func quad(x: Double, z: Double, h: Double, half: Double) -> Path {
        var p = Path()
        let pts = [(-half, -half), (half, -half), (half, half), (-half, half)].map { project(x: x + $0.0, z: z + $0.1, h: h).0 }
        p.addLines(pts)
        p.closeSubpath()
        return p
    }
}

struct TipSlab {
    let spot: Int
    let year: Int
    let path: Path
    let top: Path
    let depth: Double
    let count: Int
}

/// 5.6 Tip the map on its side.
struct PlacesTipView: View {
    let region: PlaceRegion
    @Environment(Session.self) private var session
    @Environment(Router.self) private var router
    @Environment(\.horizontalSizeClass) private var hSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var spots: [TipSpot] = []
    @State private var tilt: Double = 0
    @State private var litYear: Int?
    @State private var autoplay = false
    @State private var paths: [[GeoPoint]] = []
    @State private var playTask: Task<Void, Never>?

    private var years: [Int] {
        let all = spots.flatMap(\.years)
        guard let a = all.min(), let b = all.max() else { return [] }
        return Array(a...b)
    }

    var body: some View {
        let regular = hSize == .regular
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Every visit here").titleStyle(regular ? 58 : 48)
                Text("Each slab is a year with photos. Gaps are years you weren't here.").font(.subheadline).foregroundStyle(Tokens.textSecondary)
            }
            HStack(alignment: .top, spacing: 12) {
                yearAxis
                scene
                if regular { legend.frame(width: 260) }
            }
            .frame(maxHeight: .infinity)
            if !regular { legend }
            tiltControl
        }
        .padding(regular ? 24 : 16)
        .padding(.bottom, regular ? 0 : 20)
        .background(AmbientBackground(intensity: 0.8))
        .toolbarBackground(.hidden, for: .navigationBar)
        .task {
            session.library.ensureLoaded()
            await build()
            withAnimation(reduceMotion ? Motion.fade : .easeInOut(duration: 2.4)) { tilt = 0.78 }
            if !reduceMotion {
                try? await Task.sleep(for: .seconds(2.4))
                autoplay = true
            }
        }
        .onChange(of: autoplay) { _, on in
            playTask?.cancel()
            if on { playTask = Task { await play() } }
        }
        .onDisappear { playTask?.cancel() }
        .onChange(of: session.library.revision) { Task { await build() } }
    }

    // MARK: Scene

    private var scene: some View {
        GeometryReader { g in
            TipSceneCanvas(spots: spots, years: years, paths: paths, tilt: tilt, litYear: litYear, size: g.size)
                .contentShape(Rectangle())
                .onTapGesture { p in tap(p, size: g.size) }
                .accessibilityElement()
                .accessibilityLabel("3D view of \(spots.count) places across \(years.count) years")
                .accessibilityHint("Use the year list to pick a year")
        }
        .glass(cornerRadius: Tokens.radiusCard, fill: 0.04)
        .overlay {
            if spots.isEmpty {
                VStack(spacing: 8) {
                    if session.library.state != .ready { ProgressView().tint(.white) }
                    Text(session.library.state == .ready ? "No photos in this area" : "Reading your library…").font(.footnote).foregroundStyle(Tokens.textSecondary)
                }
            }
        }
    }

    private func tap(_ p: CGPoint, size: CGSize) {
        let slabs = TipSceneCanvas.slabs(spots: spots, years: years, tilt: tilt, litYear: litYear, size: size)
        // Front-most slab under the finger.
        guard let hit = slabs.sorted(by: { $0.depth < $1.depth }).first(where: { $0.path.contains(p) || $0.top.contains(p) }),
              let spot = spots.first(where: { $0.id == hit.spot }), let list = spot.byYear[hit.year] else { return }
        Haptics.tap()
        session.remember(list)
        router.push(.assetGrid(title: "\(spot.name) · \(hit.year)", ids: list.map(\.id)))
    }

    // MARK: Axis, legend, tilt

    private var yearAxis: some View {
        VStack(spacing: 2) {
            ForEach(years.reversed(), id: \.self) { y in
                Button {
                    autoplay = false
                    withAnimation(Motion.spring) { litYear = litYear == y ? nil : y }
                    Haptics.tick()
                } label: {
                    Text(verbatim: String(y))
                        .font(.system(size: 12, weight: litYear == y ? .heavy : .semibold).monospacedDigit())
                        .foregroundStyle(litYear == y ? .white : Tokens.textTertiary)
                        .frame(width: 46, height: 26)
                        .background { if litYear == y { Capsule().fill(session.ambient.accent.opacity(0.35)) } }
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Light \(y)")
                .accessibilityAddTraits(litYear == y ? .isSelected : [])
            }
            Spacer(minLength: 0)
        }
        .frame(width: 50)
        .gesture(DragGesture(minimumDistance: 4).onChanged { v in
            autoplay = false
            let idx = Int(v.location.y / 28)
            let ys = Array(years.reversed())
            if let y = ys[safe: max(0, min(ys.count - 1, idx))], y != litYear { litYear = y; Haptics.tick() }
        })
    }

    private var legend: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Places").capsLabel()
            ForEach(spots) { s in
                HStack(spacing: 8) {
                    RoundedRectangle(cornerRadius: 3).fill(s.color).frame(width: 14, height: 14)
                    Text("\(s.name) · \(s.yearsLabel)").font(.footnote.weight(.semibold)).foregroundStyle(.white).lineLimit(1)
                    Spacer(minLength: 0)
                    Text("\(s.byYear.values.reduce(0) { $0 + $1.count })").font(.caption).foregroundStyle(Tokens.textSecondary).tabular()
                }
            }
        }
        .padding(14)
        .glass(cornerRadius: 20, fill: 0.08)
    }

    private var tiltControl: some View {
        HStack(spacing: 12) {
            Button { autoplay.toggle() } label: {
                Image(systemName: autoplay ? "pause.fill" : "play.fill").foregroundStyle(.black).frame(width: 44, height: 44)
                    .background(Circle().fill(session.ambient.accent))
            }
            .buttonStyle(.plain)
            .accessibilityLabel(autoplay ? "Stop lighting years" : "Light each year")
            Text("Flat").font(.caption.weight(.bold)).foregroundStyle(Tokens.textSecondary)
            Slider(value: $tilt, in: 0...1).tint(session.ambient.accent).accessibilityLabel("Tilt")
            Text("On its side").font(.caption.weight(.bold)).foregroundStyle(Tokens.textSecondary)
        }
        .padding(.horizontal, 14).padding(.vertical, 6)
        .glassCapsule(fill: 0.08)
    }

    private func play() async {
        guard autoplay, !years.isEmpty else { return }
        var i = litYear.flatMap { years.firstIndex(of: $0) } ?? -1
        while autoplay && !Task.isCancelled {
            i = (i + 1) % years.count
            withAnimation(Motion.spring) { litYear = years[i] }
            try? await Task.sleep(for: .seconds(1.2))
        }
    }

    // MARK: Data

    private func build() async {
        let inside = session.library.geotagged.filter { a in
            guard let c = a.coordinate else { return false }
            return region.contains(lat: c.latitude, lon: c.longitude)
        }
        guard !inside.isEmpty else { spots = []; return }
        let cell = max(region.spanLat, region.spanLon) / 14
        var groups: [String: [Asset]] = [:]
        for a in inside {
            guard let c = a.coordinate else { continue }
            groups["\(Int((c.latitude / cell).rounded(.down)))_\(Int((c.longitude / cell).rounded(.down)))", default: []].append(a)
        }
        let top = Array(groups.values.sorted { $0.count > $1.count }.prefix(7))
        // Distinct homes: the detected home plus candidates more than 1 km from it.
        var homes: [GeoPoint] = []
        for c in session.library.homeCandidates.map(\.point) where !homes.contains(where: { $0.distanceKm(to: c) < 1 }) { homes.append(c) }
        if let h = session.library.home { homes.removeAll { $0.distanceKm(to: h) < 1 }; homes.insert(h, at: 0) }
        var usedHome: Set<Int> = []
        let centers = top.map { list in
            (list.compactMap(\.latitude).reduce(0, +) / Double(list.count), list.compactMap(\.longitude).reduce(0, +) / Double(list.count))
        }
        let minLat = centers.map(\.0).min() ?? 0, maxLat = centers.map(\.0).max() ?? 0
        let minLon = centers.map(\.1).min() ?? 0, maxLon = centers.map(\.1).max() ?? 0
        var built: [TipSpot] = []
        for (i, list) in top.enumerated() {
            let (lat, lon) = centers[i]
            // Fit the spots to the ground plane so they spread out.
            let x = maxLon > minLon ? ((lon - minLon) / (maxLon - minLon)) * 1.6 - 0.8 : 0
            let z = maxLat > minLat ? ((lat - minLat) / (maxLat - minLat)) * 1.6 - 0.8 : 0
            var byYear: [Int: [Asset]] = [:]
            for a in list { byYear[LocalClock.year(a.localDate), default: []].append(a) }
            let p = GeoPoint(lat: lat, lon: lon)
            let name: String
            if let hi = homes.firstIndex(where: { $0.distanceKm(to: p) < 0.6 }), !usedHome.contains(hi) {
                usedHome.insert(hi)
                name = hi == 0 ? "Home" : "Earlier home"
            } else {
                name = list.first?.city.map { "\($0) · spot \(i + 1)" } ?? "Spot \(i + 1)"
            }
            built.append(TipSpot(id: i, x: max(-1, min(1, x)), z: max(-1, min(1, z)), name: name, byYear: byYear, color: Tokens.yearColors[(i * 3) % Tokens.yearColors.count]))
        }
        spots = built
        // "Street paths": consecutive captures within a day, thinned.
        let sorted = inside.sorted { $0.localDate < $1.localDate }
        var ps: [[GeoPoint]] = []
        var cur: [GeoPoint] = []
        var lastDay = 0
        for a in sorted {
            guard let c = a.coordinate else { continue }
            let d = LocalClock.dayKey(a.localDate)
            if d != lastDay, cur.count > 1 { ps.append(cur); cur = [] }
            lastDay = d
            let nz = maxLat > minLat ? ((c.latitude - minLat) / (maxLat - minLat)) * 1.6 - 0.8 : 0
            let nx = maxLon > minLon ? ((c.longitude - minLon) / (maxLon - minLon)) * 1.6 - 0.8 : 0
            cur.append(GeoPoint(lat: nz, lon: nx))
        }
        if cur.count > 1 { ps.append(cur) }
        paths = Array(ps.suffix(30))
        // Name non-home spots via reverse geocoding where available.
        for i in spots.indices where !spots[i].name.hasPrefix("Home") && !spots[i].name.hasPrefix("Earlier") {
            guard let (lat, lon) = centers[safe: i] else { continue }
            if let r = try? await session.client.reverseGeocode(lat: lat, lon: lon), let city = r.city ?? r.state {
                if spots.indices.contains(i) { spots[i].name = "\(city) · spot \(i + 1)" }
            }
        }
    }
}

/// The animatable scene (tilt interpolates frame by frame).
struct TipSceneCanvas: View, Animatable {
    let spots: [TipSpot]
    let years: [Int]
    let paths: [[GeoPoint]]
    var tilt: Double
    let litYear: Int?
    let size: CGSize

    var animatableData: Double {
        get { tilt }
        set { tilt = newValue }
    }

    static let slabGap = 0.12
    static let half = 0.07

    static func slabs(spots: [TipSpot], years: [Int], tilt: Double, litYear: Int?, size: CGSize) -> [TipSlab] {
        let proj = TipProjector(size: size, tilt: tilt)
        guard let y0 = years.first else { return [] }
        var out: [TipSlab] = []
        for s in spots {
            for (y, list) in s.byYear {
                let h = Double(y - y0 + 1) * slabGap
                let lit = litYear == y
                let half = Self.half * (lit ? 1.18 : 1) * (0.75 + 0.35 * min(1, Double(list.count) / 40))
                let top = proj.quad(x: s.x, z: s.z, h: h + 0.025, half: half)
                let bottom = proj.quad(x: s.x, z: s.z, h: h, half: half)
                var body = Path()
                body.addPath(bottom)
                body.addPath(top)
                let (_, depth) = proj.project(x: s.x, z: s.z, h: h)
                out.append(TipSlab(spot: s.id, year: y, path: body.boundingRect.isEmpty ? top : Path(body.boundingRect), top: top, depth: depth, count: list.count))
            }
        }
        return out
    }

    var body: some View {
        Canvas { ctx, size in
            let proj = TipProjector(size: size, tilt: tilt)
            // Ground grid.
            var grid = Path()
            for i in stride(from: -1.0, through: 1.0, by: 0.25) {
                grid.move(to: proj.project(x: i, z: -1, h: 0).0); grid.addLine(to: proj.project(x: i, z: 1, h: 0).0)
                grid.move(to: proj.project(x: -1, z: i, h: 0).0); grid.addLine(to: proj.project(x: 1, z: i, h: 0).0)
            }
            ctx.stroke(grid, with: .color(.white.opacity(0.08)), lineWidth: 1)
            // Street paths.
            for line in paths {
                var p = Path()
                for (i, g) in line.enumerated() {
                    let pt = proj.project(x: max(-1, min(1, g.lon)), z: max(-1, min(1, g.lat)), h: 0).0
                    if i == 0 { p.move(to: pt) } else { p.addLine(to: pt) }
                }
                ctx.stroke(p, with: .color(.white.opacity(0.12)), style: StrokeStyle(lineWidth: 1.2, lineCap: .round, lineJoin: .round))
            }
            // Footprints and vertical guides.
            for s in spots {
                ctx.fill(proj.quad(x: s.x, z: s.z, h: 0, half: Self.half * 1.1), with: .color(s.color.opacity(0.35)))
                if let top = s.years.last, let y0 = years.first {
                    var guide = Path()
                    guide.move(to: proj.project(x: s.x, z: s.z, h: 0).0)
                    guide.addLine(to: proj.project(x: s.x, z: s.z, h: Double(top - y0 + 1) * Self.slabGap).0)
                    ctx.stroke(guide, with: .color(s.color.opacity(0.25)), style: StrokeStyle(lineWidth: 1, dash: [2, 3]))
                }
            }
            // Slabs, far to near.
            let slabs = Self.slabs(spots: spots, years: years, tilt: tilt, litYear: litYear, size: size).sorted { $0.depth > $1.depth }
            for sl in slabs {
                guard let s = spots.first(where: { $0.id == sl.spot }) else { continue }
                let lit = litYear == sl.year
                let dim = litYear != nil && !lit
                if lit {
                    var glow = ctx
                    glow.addFilter(.blur(radius: 10))
                    glow.fill(sl.top, with: .color(s.color.opacity(0.9)))
                }
                ctx.fill(sl.top, with: .color(s.color.opacity(dim ? 0.3 : (lit ? 1 : 0.8))))
                ctx.stroke(sl.top, with: .color(.white.opacity(lit ? 0.9 : 0.25)), lineWidth: lit ? 1.5 : 0.8)
            }
            // Year label for the lit layer.
            if let ly = litYear, let y0 = years.first {
                let p = proj.project(x: -0.95, z: -1, h: Double(ly - y0 + 1) * Self.slabGap).0
                ctx.draw(Text(verbatim: String(ly)).font(.system(size: 14, weight: .heavy).monospacedDigit()).foregroundStyle(.white), at: CGPoint(x: max(8, p.x), y: p.y), anchor: .bottomLeading)
            }
        }
    }
}
