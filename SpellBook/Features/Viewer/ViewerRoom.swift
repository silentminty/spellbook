import SwiftUI

/// The Viewer's screen and what its controls leave for the photo.
struct ViewerRoom: Equatable {
    /// The whole screen, also under the status bar and the home indicator.
    var size: CGSize
    var insets = EdgeInsets()
    /// Height of the two lines at the top.
    var headerHeight: CGFloat = 0

    /// From the safe area's top to the small line, as on Home.
    static let headerTop: CGFloat = 8
    /// From the bottom bar to the safe area's bottom, as on the spell pages.
    static let barBottom: CGFloat = 6
    static let sideMargin: CGFloat = 12
    /// Between the photo and the controls above and below it.
    static let gap: CGFloat = 18
    /// What a video's own controls take below it.
    static let videoControls: CGFloat = 60
    static let photoRadius = Tokens.radiusCard

    /// From the screen's bottom to the top of the bottom bar.
    var bottomControls: CGFloat { insets.bottom + Self.barBottom + DialStyle.height }

    /// The middle of the All photos button.
    var allPhotosButton: CGPoint {
        CGPoint(
            x: size.width - insets.trailing - Self.sideMargin - DialStyle.height / 2,
            y: size.height - bottomControls + DialStyle.height / 2)
    }

    /// Whether the photo's back has room for the map beside the words. A phone on its side is too low for that.
    static func isWideCard(_ size: CGSize) -> Bool {
        size.width > size.height && size.width >= 600 && size.height >= 400
    }

    /// Where the photo's frame may be while the controls show.
    func photoRegion(video: Bool) -> CGRect {
        let top = insets.top + Self.headerTop + headerHeight + Self.gap
        let bottom = bottomControls + Self.gap + (video ? Self.videoControls : 0)
        // The same margin on both sides, so this also holds from right to left.
        let side = Self.sideMargin + max(insets.leading, insets.trailing)
        return CGRect(x: side, y: top, width: max(1, size.width - 2 * side), height: max(1, size.height - top - bottom))
    }
}
