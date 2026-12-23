import SwiftUI
import MapKit

struct PlaceCluster: Identifiable, Hashable {
    let id: String
    let coordinate: CLLocationCoordinate2D
    let assets: [Asset]
    let order: Int
    static func == (a: PlaceCluster, b: PlaceCluster) -> Bool { a.id == b.id && a.assets.count == b.assets.count }
    func hash(into h: inout Hasher) { h.combine(id) }
}

struct RegionVisit: Identifiable {
    let id: String
    let start: Date
    let end: Date
    let assets: [Asset]
    var year: Int { LocalClock.year(start) }
}

/// Places + time state, shared with the iPad sidebar (trips list).
@Observable final class PlacesModel {
    var year: Int = LocalClock.year(Date())
    var value: Date = Date()
    var playing = false
    var withPeople: Set<String> = []
    var peopleAssetIDs: Set<String>?
    var visibleRegion: MKCoordinateRegion?
    var position: MapCameraPosition = .automatic
    var routeProgress: Double = 0
    var showVisits = false
    /// Set while the camera moves because of `fit`, so only user zooms open the visits chart.
    var programmaticMove = false

    /// Each saved trip's photos on the map; empty until `prepareTrips` is done.
    private(set) var tripPhotoIDs: [UUID: Set<String>] = [:]
    @ObservationIgnored private var preparedTrips: TripKey?
    /// The trip opened from the sidebar or its label, for when two trips share a day.
    private var chosenTripID: UUID?
    private var started = false

    struct TripKey: Equatable {
        let ready: Bool
        let revision: Int
        let trips: [SavedTrip]
    }

    private let session: Session
    init(session: Session) { self.session = session }

    var library: LibraryIndex { session.library }

    var years: [Int] {
        Array(Set(library.geotagged.map { LocalClock.year($0.localDate) })).sorted()
    }

    var yearRange: ClosedRange<Date> {
        let s = LocalClock.date(year: year), e = LocalClock.date(year: year + 1).addingTimeInterval(-1)
        return s...e
    }

    private func filtered(_ list: [Asset]) -> [Asset] {
        guard let ids = peopleAssetIDs else { return list }
        return list.filter { ids.contains($0.id) }
    }

    var yearAssets: [Asset] {
        filtered(library.geotagged.filter { LocalClock.year($0.localDate) == year }).sorted { $0.localDate < $1.localDate }
    }

    /// Your trips with days in the chosen year, oldest first.
    var trips: [SavedTrip] { session.trips.trips.filter { $0.touches(year: year) } }

    var currentTrip: SavedTrip? {
        let key = LocalClock.dayKey(value)
        let here = trips.filter { $0.startDay <= key && key <= $0.endDay }
        return here.first { $0.id == chosenTripID } ?? here.first
    }

    /// Puts the knob on a trip's first day, in its year.
    func show(_ trip: SavedTrip) {
        started = true
        chosenTripID = trip.id
        if !trip.touches(year: year) { year = trip.startDay / 10000 }
        value = max(trip.start, yearRange.lowerBound).addingTimeInterval(43200)
    }

    var tripKey: TripKey { TripKey(ready: library.state == .ready, revision: library.revision, trips: session.trips.trips) }

    /// Works out which photos belong to your trips, once per change of the library or the trips.
    func prepareTrips() {
        let key = tripKey
        guard key.ready, key != preparedTrips else { return }
        preparedTrips = key
        let assets = library.assets
        Task {
            let ids = await TripStory.mapPhotoIDs(for: key.trips, assets: assets)
            if preparedTrips == key { tripPhotoIDs = ids }
        }
    }

    private func belongs(_ asset: Asset, to trip: SavedTrip) -> Bool {
        trip.covers(asset) && tripPhotoIDs[trip.id]?.contains(asset.id) != false
    }

    /// Your trip that a photo is from.
    func trip(of asset: Asset) -> SavedTrip? { session.trips.trips.first { belongs(asset, to: $0) } }

    /// The window of assets on the map: the trip under the knob, else the last 30 days up to the knob.
    var windowAssets: [Asset] {
        if let trip = currentTrip {
            // The whole trip, also when it runs into the next year.
            return filtered(library.geotagged.filter { belongs($0, to: trip) }).sorted { $0.localDate < $1.localDate }
        }
        let all = yearAssets
        let start = value.addingTimeInterval(-30 * 86400)
        return all.filter { $0.localDate >= start && $0.localDate <= value }
    }

    func clusters(for assets: [Asset]) -> [PlaceCluster] {
        let span = visibleRegion.map { max($0.span.latitudeDelta, $0.span.longitudeDelta) } ?? 1
        let cell = max(0.0005, span / 9)
        var groups: [String: [Asset]] = [:]
        var firstSeen: [String: Int] = [:]
        for (i, a) in assets.enumerated() {
            guard let c = a.coordinate else { continue }
            let key = "\(Int((c.latitude / cell).rounded(.down)))_\(Int((c.longitude / cell).rounded(.down)))"
            groups[key, default: []].append(a)
            if firstSeen[key] == nil { firstSeen[key] = i }
        }
        return groups.map { key, list in
            let lat = list.compactMap(\.latitude).reduce(0, +) / Double(list.count)
            let lon = list.compactMap(\.longitude).reduce(0, +) / Double(list.count)
            return PlaceCluster(id: key, coordinate: CLLocationCoordinate2D(latitude: lat, longitude: lon), assets: list, order: firstSeen[key] ?? 0)
        }
        .sorted { $0.order < $1.order }
    }

    /// Route through the selected trip in capture order (thinned).
    var route: [CLLocationCoordinate2D] {
        guard currentTrip != nil else { return [] }
        let coords = windowAssets.compactMap(\.coordinate)
        guard coords.count > 1 else { return [] }
        let step = max(1, coords.count / 200)
        return stride(from: 0, to: coords.count, by: step).map { coords[$0] }
    }

    var homeDistance: (km: Double, bearing: Double)? {
        guard let home = library.home, let r = visibleRegion else { return nil }
        let c = GeoPoint(lat: r.center.latitude, lon: r.center.longitude)
        let km = c.distanceKm(to: home)
        // Only when home is off screen.
        let onScreen = abs(home.lat - r.center.latitude) < r.span.latitudeDelta / 2 && abs(home.lon - r.center.longitude) < r.span.longitudeDelta / 2
        return onScreen ? nil : (km, c.bearing(to: home))
    }

    func fit(_ assets: [Asset], animated: Bool = true) {
        let coords = assets.compactMap(\.coordinate)
        guard !coords.isEmpty else { return }
        let lats = coords.map(\.latitude), lons = coords.map(\.longitude)
        let center = CLLocationCoordinate2D(latitude: (lats.min()! + lats.max()!) / 2, longitude: (lons.min()! + lons.max()!) / 2)
        let spanDeg = max(0.02, max(lats.max()! - lats.min()!, lons.max()! - lons.min()!) * 1.6)
        let distance = max(1500, spanDeg * 111_000 * 1.9)
        let cam = MapCamera(centerCoordinate: center, distance: distance, heading: 0, pitch: 26)
        programmaticMove = true
        if animated { withAnimation(.easeInOut(duration: 1.0)) { position = .camera(cam) } } else { position = .camera(cam) }
    }

    /// Every visit to the visible region across all years.
    var regionVisits: [RegionVisit] {
        guard let r = visibleRegion else { return [] }
        let region = PlaceRegion(r)
        let inside = filtered(library.geotagged).filter { a in
            guard let c = a.coordinate else { return false }
            return region.contains(lat: c.latitude, lon: c.longitude)
        }.sorted { $0.localDate < $1.localDate }
        var visits: [RegionVisit] = []
        var cur: [Asset] = []
        for a in inside {
            if let last = cur.last, a.localDate.timeIntervalSince(last.localDate) > 2 * 86400 {
                visits.append(RegionVisit(id: cur[0].id, start: cur[0].localDate, end: last.localDate, assets: cur))
                cur = []
            }
            cur.append(a)
        }
        if let f = cur.first { visits.append(RegionVisit(id: f.id, start: f.localDate, end: cur.last!.localDate, assets: cur)) }
        return visits
    }

    var isZoomedIntoRegion: Bool {
        guard let r = visibleRegion else { return false }
        return max(r.span.latitudeDelta, r.span.longitudeDelta) < 0.6
    }

    /// Visits only make sense away from home (home is one continuous "visit").
    var regionExcludesHome: Bool {
        guard let r = visibleRegion, let h = library.home else { return true }
        return !PlaceRegion(r).contains(lat: h.lat, lon: h.lon)
    }

    func jump(to visit: RegionVisit) {
        year = visit.year
        value = visit.end
        showVisits = false
        fit(visit.assets)
    }

    func applyPeopleFilter() async {
        guard !withPeople.isEmpty else { peopleAssetIDs = nil; return }
        var ids: Set<String>?
        for p in withPeople {
            let a = Set(((try? await session.people.assets(for: p)) ?? []).map(\.id))
            ids = ids.map { $0.intersection(a) } ?? a
        }
        peopleAssetIDs = ids
    }

    /// Starts at the newest photo, unless a trip was opened or the year is chosen already.
    func startYear() {
        guard !started || !(years.contains(year) || currentTrip != nil) else { return }
        started = true
        if let latest = years.last, !years.contains(year) { year = latest }
        value = min(yearRange.upperBound, yearAssets.last?.localDate ?? yearRange.upperBound)
    }
}
