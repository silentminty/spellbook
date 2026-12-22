import Foundation

nonisolated struct PersonYearPage: Sendable {
    struct Month: Identifiable, Sendable {
        let id: Int
        let assets: [Asset]
        let photos: PhotoMosaic

        init(_ month: PersonTimeline.Month) {
            id = month.id
            assets = month.assets.reversed().map(\.asset)   // newest first, like All photos
            photos = PhotoMosaic(cover: month.cover.asset, assets: assets)
        }

        var date: Date { LocalClock.date(year: id / 100, month: id % 100) }
        var title: String { LocalClock.string(date, .monthLong) }
    }

    let year: Int
    let months: [Month]
    let assets: [Asset]

    init(year: Int, timeline: PersonTimeline) {
        self.year = year
        // Newest month first (December → January), like All photos.
        months = timeline.years.first { $0.id == year }?.months.reversed().map(Month.init) ?? []
        assets = months.flatMap(\.photos.pageOrder)
    }

    /// Leave the title visible when no month was requested or that month has no remaining photos.
    func initialSection(month: Int?) -> Int? {
        months.first { $0.id % 100 == month }?.id
    }
}
