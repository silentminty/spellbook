import CryptoKit
import Foundation
import Observation

@MainActor @Observable final class TripStore {
    enum TripError: Error { case invalidDates }

    private struct Contents: Codable {
        var version = 1
        var trips: [SavedTrip] = []
        var hiddenSuggestions: Set<String> = []
    }

    private let directory: URL
    private let server: String
    private let defaults: UserDefaults
    private var file: URL?
    private var contents = Contents()
    private(set) var userID: String?
    @ObservationIgnored var onChange: (() -> Void)?
    private(set) var loadError: String?
    private(set) var loadedExistingFile = false
    /// The trip whose page was open last, marked among all trips. Not saved.
    var opened: UUID?
    var trips: [SavedTrip] { contents.trips }
    var last: SavedTrip? { trips.max { ($0.endDay, $0.startDay) < ($1.endDay, $1.startDay) } }
    var hiddenSuggestions: Set<String> { contents.hiddenSuggestions }

    init(server: URL, directory: URL = URL.applicationSupportDirectory.appending(path: "Trips"),
         defaults: UserDefaults = .standard) {
        self.directory = directory
        self.server = server.absoluteString
        self.defaults = defaults
        if let id = defaults.string(forKey: accountKey) { load(userID: id) }
    }

    private var accountKey: String { "tripAccount-" + Self.digest(server) }
    private static func digest(_ string: String) -> String {
        SHA256.hash(data: Data(string.utf8)).map { String(format: "%02x", $0) }.joined()
    }

    static func accountFileName(server: String, userID: String) -> String {
        digest(server + "\n" + userID) + ".json"
    }

    func load(userID: String) {
        let url = directory.appending(path: Self.accountFileName(server: server, userID: userID))
        guard file != url else { return }
        self.userID = userID
        defaults.set(userID, forKey: accountKey)
        contents = Contents()
        file = nil
        loadError = nil
        loadedExistingFile = false
        do {
            let data = try Data(contentsOf: url)
            let saved = try JSONDecoder().decode(Contents.self, from: data)
            guard saved.version == 1 else { throw CocoaError(.fileReadUnknown) }
            contents = saved
            loadedExistingFile = true
        } catch let error as CocoaError where error.code == .fileReadNoSuchFile {
            // This account has no saved trips yet.
        } catch {
            loadError = error.localizedDescription
            do {
                try FileManager.default.moveItem(at: url, to: url.appendingPathExtension("unreadable-" + UUID().uuidString))
            } catch {
                loadError = error.localizedDescription
                return
            }
        }
        file = url
    }

    private func save(_ edit: (inout Contents) -> Void) throws {
        guard let file else { throw CocoaError(.fileWriteNoPermission) }
        var next = contents
        edit(&next)
        guard next.trips.allSatisfy(\.hasValidDates) else { throw TripError.invalidDates }
        next.trips.sort(by: SavedTrip.precedes)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try JSONEncoder().encode(next).write(to: file, options: .atomic)
        contents = next
        onChange?()
    }

    func add(_ trip: SavedTrip) throws {
        guard !trips.contains(where: { $0.id == trip.id }) else { return }
        try save { $0.trips.append(trip) }
    }

    func update(_ trip: SavedTrip) throws {
        guard let index = trips.firstIndex(where: { $0.id == trip.id }) else { return }
        try save { $0.trips[index] = trip }
    }

    func replace(trips: [SavedTrip], hiddenSuggestions: Set<String>) throws {
        let sorted = trips.sorted(by: SavedTrip.precedes)
        guard sorted != self.trips || hiddenSuggestions != self.hiddenSuggestions else { return }
        try save {
            $0.trips = sorted
            $0.hiddenSuggestions = hiddenSuggestions
        }
    }

    func remove(_ id: UUID) throws { try save { $0.trips.removeAll { $0.id == id } } }
    func hideSuggestion(_ id: String) throws { try save { $0.hiddenSuggestions.insert(id) } }
}
