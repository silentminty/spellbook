import SwiftUI

/// What the By heart page shows under its wall: every favorite, one section per year, newest first. Built off the main
/// thread each time the favorites change, never while the page redraws.
nonisolated struct ByHeartYears: Sendable {
    let years: [Year]
    let sections: [ByHeart.YearSection]
    let jumpRows: [PhotoSectionJumpRow]
    let total: Int

    struct Year: Sendable {
        let section: ByHeart.YearSection
        let mosaic: PhotoMosaic
        var year: Int { section.year }
    }

    static let none = ByHeartYears(favorites: [])

    init(favorites: [Asset]) {
        let sections = ByHeart.sections(favorites)
        self.sections = sections
        years = sections.compactMap { section in
            section.cover.map { Year(section: section, mosaic: PhotoMosaic(cover: $0, assets: section.assets)) }
        }
        jumpRows = sections.map { PhotoSectionJumpRow(id: $0.year, title: String($0.year), assets: $0.assets) }
        total = favorites.count
    }
}

/// One year of favorites, with the year written on its first photo.
struct ByHeartYearSection: View {
    let year: ByHeartYears.Year
    let layout: PhotoSectionGridLayout
    let selection: SelectionModel
    let open: (Asset) -> Void

    var body: some View {
        let section = year.section
        PhotoSectionMosaic(photos: year.mosaic, layout: layout, selection: selection, open: open)
            .overlay(alignment: .topLeading) {
                let side = layout.tile * 2 + ZoomLevel.months.spacing
                ZStack(alignment: .bottomLeading) {
                    LinearGradient(
                        colors: [.clear, .black.opacity(0.7)], startPoint: UnitPoint(x: 0.5, y: 0.45), endPoint: .bottom
                    )
                    .clipShape(RoundedRectangle(cornerRadius: ZoomLevel.months.tileRadius, style: .continuous))
                    VStack(alignment: .leading, spacing: 0) {
                        Text(verbatim: String(section.year)).titleStyle(side < 280 ? 44 : 58, casing: nil)
                        Text(section.subtitle).font(.subheadline.weight(.semibold))
                    }
                    .foregroundStyle(.white)
                    .dynamicTypeSize(...DynamicTypeSize.xxLarge)
                    .padding(.leading, 14)
                    // The heart and the check mark sit in the photo's lower corners.
                    .padding(.bottom, 26)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("\(section.year), \(section.subtitle)")
                    .accessibilityAddTraits(.isHeader)
                }
                .allowsHitTesting(false)
                .frame(width: side, height: side)
                .overlay(alignment: .topLeading) {
                    if selection.isSelecting { selectAll(section) }
                }
            }
    }

    private func selectAll(_ section: ByHeart.YearSection) -> some View {
        let allSelected = section.assets.allSatisfy { selection.contains($0.id) }
        return Button(allSelected ? "Deselect" : "Select all") { selection.selectAll(section.assets.map(\.id)) }
            .buttonStyle(GlassPillStyle())
            .accessibilityHint("Photos from \(String(section.year))")
            .padding(8)
    }
}
