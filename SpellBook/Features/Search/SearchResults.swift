import SwiftUI

/// A lazy grid of results. It asks for more when the last tile comes up and loads thumbnails ahead of the scroll. Put
/// it in a scroll view: one of its own would build every tile at once.
struct SearchResultsGrid: View {
    let model: SearchModel
    let items: [Asset]
    let layout: SearchPhotoGrid
    /// Tiles bloom in when the results arrive, and are simply there when they come up later.
    let blooms: Bool
    let hovers: Bool
    let prefetcher: PrefetchScheduler
    /// In date order the last tile may stay the last one when more arrive, so the spinner asks for more too.
    var spinnerAsks = false
    /// What "More like this" does in the menu of a held tile. Nil has no menu.
    var like: ((Asset) -> Void)? = nil
    let open: (Asset) -> Void

    @Environment(Session.self) private var session

    var body: some View {
        let spacing = SearchPhotoGrid.spacing
        let tile = layout.side
        let columns = layout.columns
        LazyVGrid(columns: Array(repeating: GridItem(.fixed(tile), spacing: spacing), count: columns), spacing: spacing)
        {
            ForEach(Array(items.enumerated()), id: \.element.id) { i, a in
                let isLast = i == items.count - 1
                AssetTile(asset: a, size: tile, radius: 16, hoverEnabled: hovers)
                    .bloom(delay: Motion.stagger(i % 24, step: 0.04), isOn: blooms)
                    .onTapGesture { open(a) }
                    .moreLikeThisMenu(a, like)
                    .onAppear {
                        if isLast { model.loadMore() }
                        warmThumbnails(around: i / columns)
                    }
                    // It became the last one on screen: the one after it was deleted.
                    .onChange(of: isLast) { if isLast { model.loadMore() } }
            }
        }
        .frame(maxWidth: .infinity)
        .id(model.generation)
        if model.canLoadMore {
            ProgressView().tint(.white).frame(maxWidth: .infinity).padding()
                .id(spinnerAsks ? items.count : 0)
                .onScrollVisibilityChange(threshold: 0.1) { if $0 && spinnerAsks { model.loadMore() } }
        }
    }

    /// Loads the thumbnails of the rows that come next, so they are there when the rows are.
    private func warmThumbnails(around row: Int) {
        let pipeline = session.pipeline
        let items = items
        let columns = layout.columns
        prefetcher.request(center: row) { center, forward in
            let ids = PrefetchWindow.ids(
                itemIDs: items.map(\.id), columns: columns, center: center, reach: 10, limit: 60, forward: forward,
                skip: { pipeline.cached($0, .thumbnail) != nil })
            pipeline.setThumbnailWindow(ids)
        }
    }
}

extension View {
    /// The menu of a held photo in Search's results.
    @ViewBuilder func moreLikeThisMenu(_ asset: Asset, _ like: ((Asset) -> Void)?) -> some View {
        if let like {
            contextMenu {
                Button {
                    like(asset)
                } label: {
                    Label("More like this", systemImage: "circle.hexagongrid")
                }
            }
        } else {
            self
        }
    }
}

/// "In these": the people recognized across the top results. A tap adds one to the search.
struct SearchFaces: View {
    let model: SearchModel

    @Environment(\.searchHovers) private var hovers
    @Environment(Router.self) private var router

    var body: some View {
        if !model.faces.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                Text("In these").capsLabel()
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 14) {
                        ForEach(model.faces, id: \.id) { f in
                            Button {
                                model.addPerson(f.name)
                            } label: {
                                VStack(spacing: 6) {
                                    PersonAvatar(personId: f.id, size: 54)
                                        .overlay(Circle().strokeBorder(Tokens.glassStroke, lineWidth: 1))
                                    Text(f.name).font(.caption.weight(.semibold)).foregroundStyle(.white).lineLimit(1)
                                }
                                .frame(width: 66)
                            }
                            .buttonStyle(.plain)
                            .modifier(PointerLift(on: hovers))
                            .simultaneousGesture(
                                LongPressGesture(minimumDuration: 0.45).onEnded { _ in
                                    Haptics.tap()
                                    router.openPeople(f.id)
                                }
                            )
                            .accessibilityAction(named: "\(f.name) over time") { router.openPeople(f.id) }
                            .accessibilityLabel("\(f.name), in \(f.count) results")
                            .accessibilityHint("Adds \(f.name) to the search")
                        }
                    }
                }
            }
        }
    }
}
