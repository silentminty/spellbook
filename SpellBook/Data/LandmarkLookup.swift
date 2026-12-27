import CoreLocation
import MapKit

/// Asks Apple Maps what is at a place the server knows no town for: a national park, or at least the state.
nonisolated enum LandmarkLookup {
    /// Nil inside means there is nothing to say about the place. Throws when Apple Maps can't be asked now.
    @MainActor static func landmark(at point: GeoPoint) async throws -> WideWorldName.Landmark {
        guard let request = MKReverseGeocodingRequest(location: CLLocation(latitude: point.lat, longitude: point.lon))
        else {
            return .init()
        }
        guard let place = try await request.mapItems.first?.placemark else { return .init() }
        // Not the town: for a glacier that is where its mail would go, hours away.
        let state = WideWorldName.fullState(place.administrativeArea)
        let name = place.areasOfInterest?.first { $0 != place.country && $0 != state }
        return .init(name: name, state: state)
    }
}
