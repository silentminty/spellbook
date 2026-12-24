import Foundation

/// Numbers for planning the Daydream spell (hidden Settings → Developer): how many photos still carry their camera's
/// details, how they spread over the day, and how long the server takes to list them. The report holds only counts and
/// times: no names, places, file names or ids.
nonisolated enum DaydreamStats {
    struct Photo: Sendable, Equatable {
        let id: String
        let localDate: Date
        let hasCamera: Bool
        let hasPlace: Bool
        let fileName: String

        init(id: String, localDate: Date, hasCamera: Bool, hasPlace: Bool, fileName: String) {
            self.id = id
            self.localDate = localDate
            self.hasCamera = hasCamera
            self.hasPlace = hasPlace
            self.fileName = fileName
        }

        init(dto: AssetDTO) {
            let exif = dto.exifInfo
            self.init(id: dto.id, localDate: dto.localDateTime,
                      hasCamera: [exif?.make, exif?.model].contains { $0?.isEmpty == false },
                      hasPlace: exif?.latitude != nil && exif?.longitude != nil,
                      fileName: dto.originalFileName)
        }
    }

    /// One timed listing: every page of one search. Counts only the time spent waiting for the server.
    struct Timing: Sendable, Equatable {
        var count = 0
        var pages = 0
        var firstPage = 0.0
        var slowestPage = 0.0
        var total = 0.0

        mutating func add(_ photos: Int, took time: Double) {
            if pages == 0 { firstPage = time }
            count += photos
            pages += 1
            slowestPage = max(slowestPage, time)
            total += time
        }

        var line: String {
            "\(count) photos, \(pages) requests, first \(seconds(firstPage)), slowest \(seconds(slowestPage)), all \(seconds(total))"
        }
    }

    static func seconds(_ value: Double) -> String { String(format: "%.1f s", locale: Locale(identifier: "en_US_POSIX"), value) }

    static func percent(_ part: Int, of whole: Int) -> String {
        whole == 0 ? "0%" : "\(Int((Double(part) / Double(whole) * 100).rounded()))%"
    }

    /// WhatsApp's own file names ("IMG-20240101-WA0001.jpg", "WhatsApp Image 2024-01-01 at …").
    static func isWhatsAppName(_ name: String) -> Bool {
        name.localizedCaseInsensitiveContains("whatsapp")
            || name.range(of: #"^(IMG|VID)-\d{8}-WA\d+"#, options: [.regularExpression, .caseInsensitive]) != nil
    }

    /// Photos and different years in each hour of the day, 0 to 23.
    static func hours(_ dates: [Date]) -> [(photos: Int, years: Int)] {
        var photos = [Int](repeating: 0, count: 24)
        var years = [Set<Int>](repeating: [], count: 24)
        for date in dates {
            let hour = LocalClock.hour(date)
            photos[hour] += 1
            years[hour].insert(LocalClock.year(date))
        }
        return zip(photos, years).map { ($0, $1.count) }
    }

    /// What the full listing shows about camera details.
    static func coverage(_ photos: [Photo]) -> [String] {
        let camera = photos.filter(\.hasCamera), without = photos.filter { !$0.hasCamera }
        func row(_ title: String, _ list: [Photo]) -> String { "\(title): \(list.count) (\(percent(list.count, of: photos.count)))" }
        let whatsApp = photos.filter { isWhatsAppName($0.fileName) }
        return [
            "Photos: \(photos.count)",
            row("With camera details", camera),
            row("Camera and place", camera.filter(\.hasPlace)),
            row("Camera, no place", camera.filter { !$0.hasPlace }),
            row("Place, no camera", without.filter(\.hasPlace)),
            row("Neither", without.filter { !$0.hasPlace }),
            "No camera, PNG: \(without.filter { $0.fileName.lowercased().hasSuffix(".png") }.count)",
            "WhatsApp file names: \(whatsApp.count), of them with camera details: \(whatsApp.filter(\.hasCamera).count)",
        ]
    }

    static func hourLines(_ dates: [Date]) -> [String] {
        hours(dates).enumerated().map { hour, value in
            String(format: "%02d:00", hour) + "  \(value.photos) photos, \(value.years) years"
        }
    }

    /// How many of the 24 hours have a photo.
    static func hoursCovered(_ dates: [Date]) -> Int { hours(dates).count { $0.photos > 0 } }

    /// Whether asking the server for photos with camera details finds the same ones as reading every photo.
    static func comparison(filtered: Set<String>, full: [Photo]) -> String {
        let expected = Set(full.lazy.filter(\.hasCamera).map(\.id))
        if filtered == expected { return "Same photos as the full list: yes" }
        return "Same photos as the full list: no, \(expected.subtracting(filtered).count) missing, \(filtered.subtracting(expected).count) extra"
    }
}
