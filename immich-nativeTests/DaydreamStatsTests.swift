import Foundation
import Testing
@testable import immich_native

struct DaydreamStatsTests {
    private func photo(
        _ id: String, year: Int = 2024, hour: Int = 9, camera: Bool = true, place: Bool = true,
        name: String = "IMG_0001.HEIC"
    ) -> DaydreamStats.Photo {
        let date = LocalClock.calendar.date(from: DateComponents(year: year, month: 5, day: 4, hour: hour))!
        return .init(id: id, localDate: date, hasCamera: camera, hasPlace: place, fileName: name)
    }

    @Test func whatsAppNames() {
        #expect(CameraPhotos.isWhatsAppName("IMG-20240101-WA0001.jpg"))
        #expect(CameraPhotos.isWhatsAppName("WhatsApp Image 2024-01-01 at 10.00.00.jpeg"))
        #expect(!CameraPhotos.isWhatsAppName("IMG_0001.HEIC"))
    }

    @Test func coverageCountsEachKind() {
        let lines = DaydreamStats.coverage([
            photo("a"), photo("b", place: false),
            photo("c", camera: false, place: false, name: "IMG-20240101-WA0001.jpg"),
            photo("d", camera: false, place: false, name: "Shot.PNG"),
        ])
        #expect(lines.contains("With camera details: 2 (50%)"))
        #expect(lines.contains("Camera, no place: 1 (25%)"))
        #expect(lines.contains("Neither: 2 (50%)"))
        #expect(lines.contains("No camera, PNG: 1"))
        #expect(lines.contains("WhatsApp file names: 1, of them with camera details: 0"))
        #expect(DaydreamStats.coverage([]).contains("With camera details: 0 (0%)"))
    }

    @Test func hoursCountPhotosAndYears() {
        let dates = [photo("a", year: 2020), photo("b", year: 2021), photo("c", year: 2021), photo("d", hour: 23)].map(
            \.localDate)
        let hours = DaydreamStats.hours(dates)
        #expect(hours.count == 24)
        #expect(hours[9].photos == 3 && hours[9].years == 2)
        #expect(DaydreamStats.hoursCovered(dates) == 2)
        #expect(DaydreamStats.hourLines(dates)[9] == "09:00  3 photos, 2 years")
    }

    @Test func timingAddsUpRequests() {
        var timing = DaydreamStats.Timing()
        timing.add(1000, took: 0.5)
        timing.add(200, took: 1.25)
        #expect(timing.count == 1200 && timing.pages == 2)
        #expect(timing.firstPage == 0.5 && timing.slowestPage == 1.25 && timing.total == 1.75)
    }

    @Test func comparisonNamesTheDifference() {
        let full = [photo("a"), photo("b"), photo("c", camera: false)]
        #expect(DaydreamStats.comparison(filtered: ["a", "b"], full: full) == "Same photos as the full list: yes")
        #expect(
            DaydreamStats.comparison(filtered: ["a", "c"], full: full)
                == "Same photos as the full list: no, 1 missing, 1 extra")
    }
}
