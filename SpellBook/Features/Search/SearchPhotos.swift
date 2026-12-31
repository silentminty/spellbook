import SwiftUI

/// The same results in the sheet and the panel, including the two rows above the faces.
struct SearchPhotos: View {
    let model: SearchModel
    let photos: [Asset]
    let layout: SearchPhotoGrid
    let bloomed: Int
    let scroll: SearchSheetScroll
    @Binding var position: ScrollPosition
    @Binding var gridFrame: CGRect?
    let like: ((Asset) -> Void)?
    let open: (Asset) -> Void
    @Environment(\.searchHovers) private var hovers
    @State private var prefetcher = PrefetchScheduler()

    /// What the grid under the large photo and its neighbors shows.
    private struct Grid: Equatable {
        let generation: Int
        let layout: SearchPhotoGrid
        let ids: [String]
    }

    var body: some View {
        let newest = model.newestFirst && model.canSortNewest
        let grid = Array(photos.dropFirst(layout.topCount))
        return VStack(spacing: 14) {
            if let error = model.error {
                HStack {
                    Label(error, systemImage: "exclamationmark.triangle").font(.footnote).foregroundStyle(
                        Color(hex: 0xFFB4A8))
                    Spacer()
                    Button("Retry") { model.retry() }.buttonStyle(GlassPillStyle()).frame(minHeight: Tokens.tapTarget)
                }
            }
            if model.searchedOnce && photos.isEmpty && !model.isSearching && !model.isListening && model.error == nil {
                Text("No matches. Try other words or another mode.").font(.callout).foregroundStyle(
                    Tokens.textSecondary
                ).padding(.top, 8)
            }
            VStack(spacing: SearchPhotoGrid.spacing) {
                if !photos.isEmpty {
                    SearchTopPhotos(
                        photos: Array(photos.prefix(layout.topCount)), layout: layout, isNewest: newest, like: like,
                        open: open
                    )
                    .id("top-\(model.generation)-\(newest)")
                }
                SearchFaces(model: model).frame(maxWidth: .infinity, alignment: .leading).padding(.vertical, 6)
                VStack(spacing: SearchPhotoGrid.spacing) {
                    SearchResultsGrid(
                        model: model, items: grid, layout: layout, blooms: bloomed != model.generation,
                        hovers: hovers, prefetcher: prefetcher, spinnerAsks: newest, like: like, open: open)
                }
                .onGeometryChange(for: CGRect.self) {
                    $0.frame(in: .named("searchResults"))
                } action: {
                    gridFrame = $0
                }
                .onGeometryChange(for: CGFloat.self) {
                    $0.frame(in: .scrollView).minY
                } action: {
                    scroll.gridTop = $0
                }
            }
        }
        // Its own space: the sheet moves the photos while it unfolds, and that must not count.
        .coordinateSpace(name: "searchResults")
        .onChange(of: Grid(generation: model.generation, layout: layout, ids: grid.map(\.id))) {
            keepPlace(from: $0, to: $1)
        }
    }

    /// Photos that load later go where their dates put them. The page moves with the ones it shows.
    private func keepPlace(from old: Grid, to new: Grid) {
        let step = layout.side + SearchPhotoGrid.spacing
        guard old.layout == new.layout, model.newestFirst, old.generation == new.generation, scroll.gridTop < 0 else {
            return
        }
        let rows = SearchShape.rowsAdded(
            above: Int(-scroll.gridTop / step), columns: layout.columns, from: old.ids, to: new.ids)
        if rows != 0 { position.scrollTo(y: scroll.offset + CGFloat(rows) * step) }
    }
}
