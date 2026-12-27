import Foundation

/// The photos that come with the app, for "Try with sample photos". Made by `Tools/SampleLibrary/make.py`.
nonisolated struct SampleLibrary: Sendable {
    /// What stands in for a server address while the sample photos are open. Nothing is ever sent to it.
    static let server = URL(string: "samples://library")!
    static let title = "Sample photos"
    static let user = UserDTO(id: "sample-user", name: "Guest", email: "")
    static var session: StoredSession { StoredSession(serverURL: server, apiKey: "samples") }

    struct Place: Decodable, Sendable {
        let city: String
        let state: String
        let country: String
        let lat: Double
        let lon: Double
        /// Hours from GMT.
        let offset: Double
    }

    struct Item: Decodable, Sendable {
        let id: String
        let title: String
        let words: [String]
        let place: String?
        /// "yyyy-MM-dd HH:mm", or else `yearsAgo` or `daysAgo` with `time`.
        let taken: String?
        let yearsAgo: Int?
        let daysAgo: Int?
        let time: String?
        let favorite: Bool?
        let live: Bool?
        /// Milliseconds.
        let video: Int?
        let stackedOn: String?
        let person: String?
        /// Left, top, right and bottom, in parts of the photo.
        let face: [Double]?
        let width: Int
        let height: Int
        let thumbhash: String
    }

    private struct File: Decodable {
        let places: [String: Place]
        let people: [String]
        let photos: [Item]
    }

    let places: [String: Place]
    let people: [String]
    let items: [Item]

    init() {
        let file = Self.url("library", "json").flatMap { try? Data(contentsOf: $0) }
            .flatMap { try? JSONDecoder().decode(File.self, from: $0) }
        assert(file != nil, "sample-library.json is missing or can't be read")
        places = file?.places ?? [:]
        people = file?.people ?? []
        items = file?.photos ?? []
    }

    static func photoFile(_ id: String) -> URL? { url(id, "heic") }
    /// The file of a video, or of the moving part of a Live Photo.
    static func clipFile(_ id: String) -> URL? { url(id, "mp4") }

    private static func url(_ name: String, _ type: String) -> URL? {
        Bundle.main.url(forResource: "sample-\(name)", withExtension: type)
    }

    // MARK: Dates

    /// The year the newest photos were taken in.
    private static let newestYear = 2025

    /// When `item` was taken, by the clock on the wall. The library moves along with the calendar: the newest photos are
    /// always from the last twelve months, and some are always from today's date in earlier years.
    static func localDate(of item: Item, now: Date) -> Date {
        let calendar = LocalClock.calendar
        let today = calendar.startOfDay(for: now)
        if let taken = item.taken, let date = parse(taken) {
            let years = calendar.component(.year, from: now) - newestYear
            let moved = calendar.date(byAdding: .year, value: years, to: date) ?? date
            return moved <= now ? moved : calendar.date(byAdding: .year, value: years - 1, to: date) ?? date
        }
        let day =
            item.yearsAgo.flatMap { calendar.date(byAdding: .year, value: -$0, to: today) }
            ?? calendar.date(byAdding: .day, value: -(item.daysAgo ?? 1), to: today) ?? today
        let time = (item.time ?? "12:00").split(separator: ":").compactMap { Int($0) }
        guard time.count == 2 else { return day }
        return day.addingTimeInterval(TimeInterval(time[0] * 3600 + time[1] * 60))
    }

    private static func parse(_ text: String) -> Date? {
        let parts = text.split { "- :".contains($0) }.compactMap { Int($0) }
        guard parts.count == 5 else { return nil }
        return LocalClock.calendar.date(
            from: DateComponents(year: parts[0], month: parts[1], day: parts[2], hour: parts[3], minute: parts[4]))
    }
}
