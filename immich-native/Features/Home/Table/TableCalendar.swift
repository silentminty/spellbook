import SwiftUI

/// Years ago today as a tear-off calendar: the month and the day. Awake, the page lifts and shows a photo from
/// this day in an earlier year, the one its Bento tile has in front. Drawn on a 130 × 150 sheet.
struct TableCalendar: View {
    /// The earlier years with photos from this day, newest first.
    let groups: [Spells.YearGroup]
    let today: Date
    let size: CGSize
    let wake: TableWake

    @Environment(Session.self) private var session
    @Environment(AppModel.self) private var app
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// Who is in the front year's photos, so the same one is picked as on the Bento tile.
    @State private var people: (lookup: Lookup, byAssetID: YearsAgoTodayPeopleStore.PeopleByAssetID)?

    private struct Lookup: Equatable {
        let dayKey: Int
        let year: Int?
    }

    private struct Load: Equatable {
        let lookup: Lookup
        let now: Bool
    }

    var body: some View {
        let online = app.network.isOnline
        let lookup = Lookup(dayKey: LocalClock.dayKey(today), year: groups.first?.year)
        // Asked for when the page first lifts: until then it covers the photo.
        let load = Load(lookup: lookup, now: wake.isOpen && online)
        let cover = groups.first.flatMap {
            Spells.yearsAgoTodayCover(
                $0.assets, peopleByAssetID: online && people?.lookup == lookup ? people?.byAssetID : nil)
        }
        ZStack(alignment: .topLeading) {
            RoundedRectangle(cornerRadius: 6).fill(Color(hex: 0xCFC8BA))
                .background { TableShadow(drop: wake.isOpen ? 14 : 7) }
                .onSheet(6, 10, 118, 136)
            RoundedRectangle(cornerRadius: 6).fill(Color(hex: 0xF7F3EA)).onSheet(4, 6, 118, 136)
            photo(cover).onSheet(10, 42, 106, 94)
            page
                .offset(x: wake.isOpen ? -8 : 0, y: wake.isOpen ? 4 : 0)
                .rotationEffect(.degrees(wake.isOpen ? -13 : 0), anchor: UnitPoint(x: 63.0 / 130, y: 36.0 / 150))
                .animation(reduceMotion ? nil : wake.motion, value: wake.isOpen)
            header.onSheet(4, 6, 118, 32)
        }
        .tableSheet(130, 150, in: size)
        .task(id: load) {
            guard load.now, people?.lookup != lookup, let year = lookup.year else { return }
            let found = await session.yearsAgoTodayPeople.people(today: today, years: [year])
            if !Task.isCancelled { people = (lookup, found) }
        }
    }

    @ViewBuilder private func photo(_ cover: Asset?) -> some View {
        if let cover {
            AssetImage(id: cover.id, thumbhash: cover.thumbhash).id(cover.id)
        } else {
            Color(hex: 0xCFC8BA)
        }
    }

    /// The loose page with the day on it, curved along its lower edge.
    private var page: some View {
        ZStack(alignment: .topLeading) {
            Path { path in
                path.move(to: CGPoint(x: 4, y: 36))
                path.addLine(to: CGPoint(x: 122, y: 36))
                path.addLine(to: CGPoint(x: 122, y: 134))
                path.addQuadCurve(to: CGPoint(x: 4, y: 134), control: CGPoint(x: 62, y: 148))
                path.closeSubpath()
            }
            .fill(Color(hex: 0xFBF8F1))
            Text(verbatim: String(LocalClock.dayKey(today) % 100))
                .font(.system(size: 72, weight: .thin))
                .tracking(-3)
                .foregroundStyle(Color(hex: 0x23212A))
                .fixedSize()
                .onSheet(4, 39, 118, 90)
        }
        .frame(width: 130, height: 150, alignment: .topLeading)
    }

    private var header: some View {
        UnevenRoundedRectangle(topLeadingRadius: 6, topTrailingRadius: 6)
            .fill(Color(hex: 0xC6483C))
            .overlay {
                Text(LocalClock.calendar.shortMonthSymbols[LocalClock.monthKey(today) % 100 - 1].uppercased())
                    .font(.system(size: 15, weight: .bold))
                    .tracking(3)
                    .foregroundStyle(.white)
            }
    }
}
