import SwiftUI

/// The top of the iPhone's photo page: when and where the photo was taken, Download, More like this and Share.
struct PhotoPageHeader<Star: View>: View {
    let heading: PhotoHeading
    /// "Fri → Mon · 3 days", shown in the small line for a moment after crossing a gap.
    let gapNote: String?
    let accent: Color
    let hint: String
    let turnOver: () -> Void
    let share: () -> Void
    let download: () -> Void
    /// The photo is on its way to Apple Photos.
    let isSaving: Bool
    /// Given the middle of its button in the window. Nil has no button.
    let moreLikeThis: ((CGPoint) -> Void)?
    /// False for a photo that is only on this phone: it is in Apple Photos already, and the server can't look for it.
    let isUploaded: Bool
    /// Nil while the spells are off. Otherwise it keeps its room when no spell fits.
    let star: Star?

    @State private var moreCenter = CGPoint.zero

    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            Button(action: turnOver) { lines }
                .buttonStyle(.plain)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("\(heading.title), \(heading.detail)")
                .accessibilityAddTraits(.isButton)
                .accessibilityHint(hint)
            if let star { star.padding(.top, 4) }
            onServer(
                PhotoHeaderButton(icon: "arrow.down.to.line", label: "Download", isBusy: isSaving, action: download))
            if let moreLikeThis {
                onServer(
                    PhotoHeaderButton(icon: "circle.hexagongrid", label: "More like this") {
                        moreLikeThis(moreCenter)
                    }
                    .onGeometryChange(for: CGPoint.self) {
                        let frame = $0.frame(in: .global)
                        return CGPoint(x: frame.midX, y: frame.midY)
                    } action: {
                        moreCenter = $0
                    })
            }
            // The arrow makes the symbol look low in a circle.
            PhotoHeaderButton(icon: "square.and.arrow.up", label: "Share", iconOffset: -1.5, action: share)
        }
        .padding(.leading, 20).padding(.trailing, 14)
        // Beyond this the lines would leave the photo little room.
        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
    }

    /// Kept in place, unseen, for a photo that is only on this phone.
    private func onServer(_ button: some View) -> some View {
        button
            .opacity(isUploaded ? 1 : 0)
            .disabled(!isUploaded)
            .accessibilityHidden(!isUploaded)
    }

    /// Both lines keep their height when a long text shrinks, so the photo's frame is the same on every page.
    private var lines: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(verbatim: "0").capsLabel().hidden()
                .frame(maxWidth: .infinity, alignment: .leading)
                .overlay(alignment: .leading) { smallLine.capsLabel().tabular().photoTextShadow() }
            Text(verbatim: "0").titleStyle(46, lines: 1).hidden()
                .frame(maxWidth: .infinity, alignment: .leading)
                .overlay(alignment: .leading) { Text(heading.title).titleStyle(46, lines: 1).photoTextShadow() }
        }
        .contentShape(Rectangle())
    }

    @ViewBuilder private var smallLine: some View {
        if let gapNote {
            Text(gapNote).foregroundStyle(accent).lineLimit(1).minimumScaleFactor(0.7)
                .id(gapNote)
                .transition(.blurReplace)
        } else {
            ViewThatFits(in: .horizontal) {
                Text(heading.detail)
                Text(heading.shortDetail)
            }
            .lineLimit(1)
            .transition(.blurReplace)
        }
    }
}

/// A round glass button at the top of the photo page.
private struct PhotoHeaderButton: View {
    let icon: String
    let label: String
    var iconOffset: CGFloat = 0
    var isBusy = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: icon).font(.system(size: 17, weight: .semibold))
                .foregroundStyle(.white)
                .offset(y: iconOffset)
                .opacity(isBusy ? 0 : 1)
                .overlay { if isBusy { ProgressView().tint(.white) } }
                .frame(width: Tokens.tapTarget, height: Tokens.tapTarget)
                .barGlass(Circle())
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .disabled(isBusy)
        .accessibilityLabel(label)
        .accessibilityValue(isBusy ? "Saving" : "")
        .padding(.top, 4)
    }
}

/// The bottom of the iPhone's photo page, with the sizes and places of the spell pages' bottom bars: back, the glass bar
/// with the filmstrip, and All photos.
struct PhotoPageBar<Strip: View>: View {
    let back: BackTarget
    let isFavorite: Bool
    /// Looking for the photo's copy on this phone before deleting it.
    let deleteIsWaiting: Bool
    /// False for a photo that is only on this phone: there is nothing to favorite on the server.
    let isUploaded: Bool
    let close: () -> Void
    let favorite: () -> Void
    let delete: () -> Void
    /// Nil when the photo was opened from All photos: back leads there already.
    let openAllPhotos: (() -> Void)?
    @ViewBuilder var strip: Strip

    var body: some View {
        HStack(spacing: 8) {
            BackOrb(target: back, action: close)
            HStack(spacing: 0) {
                ViewerBarButton(
                    icon: isFavorite ? "heart.fill" : "heart", label: isFavorite ? "Unfavorite" : "Favorite",
                    tint: isFavorite ? ViewerBarButton.heart : .white, action: favorite
                )
                .symbolEffect(.bounce, value: isFavorite)
                .needsUpload(isUploaded)
                strip
                ViewerBarButton(icon: "trash", label: "Delete", tint: ViewerBarButton.trash, action: delete)
                    .opacity(deleteIsWaiting ? 0.5 : 1)
            }
            .padding(.horizontal, 3)
            .frame(height: DialStyle.height)
            .barGlass(Capsule())
            if let openAllPhotos { TimelineOrb(action: openAllPhotos) }
        }
        .padding(.horizontal, ViewerRoom.sideMargin).padding(.bottom, ViewerRoom.barBottom)
    }
}

extension View {
    /// Dims and turns off a control that needs the photo to be on the server.
    func needsUpload(_ isUploaded: Bool) -> some View {
        disabled(!isUploaded).opacity(isUploaded ? 1 : 0.35)
    }
}

/// An icon in the Viewer's glass bar.
struct ViewerBarButton: View {
    static let heart = Color(hex: 0xFF6482)
    static let trash = Color(hex: 0xFF8A80)

    let icon: String
    let label: String
    var tint: Color = .white
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: icon).font(.system(size: 17, weight: .semibold)).foregroundStyle(tint)
                .frame(width: Tokens.tapTarget, height: Tokens.tapTarget)
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }
}
