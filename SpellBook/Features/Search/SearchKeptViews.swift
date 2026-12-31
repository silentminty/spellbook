import SwiftUI

/// "Keep" for what is searched for now. It then reads "Kept", and a second tap lets go of it.
struct SearchKeepButton: View {
    let model: SearchModel

    @Environment(Session.self) private var session

    var body: some View {
        let kept = session.search.kept.isKept(model.text, mode: model.mode)
        Button {
            Haptics.tap()
            if !kept { model.wasUseful(photo: model.currentResults.first) }
            session.search.kept.toggle(
                model.text, mode: model.mode, photos: model.currentResults.map(SearchBubble.Photo.init(asset:)))
        } label: {
            Text(kept ? "Kept" : "Keep").contentTransition(.opacity)
        }
        .buttonStyle(GlassPillStyle(prominent: kept))
        .animation(Motion.snappy, value: kept)
        .accessibilityLabel(kept ? "Kept" : "Keep this search")
        .accessibilityHint(kept ? "Lets go of it" : "")
    }
}

/// The kept searches under the bubbles, newest first: each one's first photo with its words. A tap runs it again;
/// holding it offers to remove it.
struct SearchKeptRow: View {
    var regular = false
    let open: (KeptSearch) -> Void

    @Environment(Session.self) private var session
    @Environment(\.searchHovers) private var hovers
    @Environment(\.displayScale) private var displayScale
    /// The cards grow with the text, a little.
    @ScaledMetric(relativeTo: .subheadline) private var scale: CGFloat = 1

    var body: some View {
        let searches = session.search.kept.all
        if !searches.isEmpty {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 10) {
                    ForEach(searches) { card($0) }
                }
                .padding(.horizontal, 16)
                .animation(Motion.spring, value: searches.map(\.id))
            }
            .defaultScrollAnchor(regular ? .center : .leading, for: .alignment)
            .scrollClipDisabled()
        }
    }

    private func card(_ search: KeptSearch) -> some View {
        let side = min(max(scale, 1), 1.3)
        let size = CGSize(width: (regular ? 156 : 132) * side, height: (regular ? 92 : 80) * side)
        let shape = RoundedRectangle(cornerRadius: 20, style: .continuous)
        let photo = search.photos.first { !session.actions.removedIDs.contains($0.id) }
        return Button {
            Haptics.tap()
            open(search)
        } label: {
            ZStack(alignment: .bottomLeading) {
                if let photo {
                    AssetImage(
                        id: photo.id, thumbhash: photo.thumbhash, size: .thumbnail,
                        maxPixel: Int(size.width * displayScale))
                } else {
                    Color.white.opacity(0.1)
                }
                LinearGradient(colors: [.clear, .black.opacity(0.8)], startPoint: .center, endPoint: .bottom)
                HStack(spacing: 4) {
                    if search.mode != .smart { Image(systemName: search.mode.icon).font(.caption2.weight(.bold)) }
                    Text(search.words).font(.subheadline.weight(.bold)).lineLimit(2)
                        .multilineTextAlignment(.leading)
                }
                .foregroundStyle(.white)
                .padding(.horizontal, 12).padding(.bottom, 9)
            }
            .frame(width: size.width, height: size.height)
            .clipShape(shape)
            .overlay(shape.strokeBorder(Tokens.glassStroke, lineWidth: 1))
            .contentShape(shape)
        }
        .buttonStyle(.plain)
        .modifier(PointerLift(on: hovers))
        .contextMenu {
            Button("Remove", systemImage: "trash", role: .destructive) { session.search.kept.remove(search) }
        }
        .transition(.opacity)
        .accessibilityLabel(
            search.mode == .smart
                ? "Kept search, \(search.words)" : "Kept search, \(search.words), \(search.mode.title)")
    }
}
