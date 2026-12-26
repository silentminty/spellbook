import SwiftUI
import UIKit

/// How a page draws a photo: the whole picture's frame, in the coordinates of the page's `PhotoFlightAnchorView`.
struct PhotoFlightPose: Equatable {
    let assetID: String
    let image: UIImage
    let frame: CGRect
    /// The opening the photo shows through, when that isn't the whole anchor view.
    var opening: CGRect?

    static func == (a: Self, b: Self) -> Bool {
        a.assetID == b.assetID && a.image === b.image && a.frame == b.frame && a.opening == b.opening
    }
}

/// Remembers where a page shows its photo, so the photo can lift off from there.
@MainActor final class PhotoFlightAnchor {
    private(set) weak var view: UIView?
    var pose: PhotoFlightPose?
    // For the flight between a Home tile and its page (`TileFlight`).
    /// The corners of the photo's opening.
    var cornerRadius: CGFloat = 0
    /// How many points at the bottom of the photo melt into the page.
    var melt: CGFloat = 0
    /// Where Spin's tray is on its tile, in the anchor view's coordinates.
    var companion: CGRect?
    /// Brings `pose` up to date, for a page that doesn't do so by itself.
    var refresh: (() -> Void)?
    /// How this photo would lie in the tile's opening when the tile shows another one. Nil fills it.
    var fit: ((CGSize) -> CGRect)?

    func attach(_ view: UIView) { self.view = view }
}

struct PhotoFlightAnchorView: UIViewRepresentable {
    let anchor: PhotoFlightAnchor

    func makeUIView(context: Context) -> UIView {
        let view = UIView()
        view.isUserInteractionEnabled = false
        anchor.attach(view)
        return view
    }

    func updateUIView(_ view: UIView, context: Context) { anchor.attach(view) }
}

/// One photo on its way from a spell's page to its tile in All photos.
///
/// A picture of the old page covers the window while All photos is pushed underneath without its slide. Once the grid is in
/// place, the picture fades and the photo shrinks into its tile. If the grid never gets there, everything just fades.
@MainActor final class PhotoFlight {
    let assetID: String
    private let stage: UIView
    private let page: UIView
    private let photo: UIView
    private let picture: UIImageView
    private let caption: UIView?
    private var timeout: Task<Void, Never>?
    private(set) var isOver = false

    /// What stays in the photo's place on the old page while that fades.
    enum Leaving {
        case color(Color)
        /// For a photo that fills the screen: a soft copy that melts into the page at the bottom.
        case blur(thumbhash: String?)

        fileprivate func view(frame: CGRect, cornerRadius: CGFloat) -> UIView {
            let view = UIImageView(frame: frame)
            view.clipsToBounds = true
            view.layer.cornerRadius = cornerRadius
            switch self {
            case .color(let color): view.backgroundColor = UIColor(color)
            case .blur(let hash):
                view.backgroundColor = UIColor(white: 0.12, alpha: 1)
                view.contentMode = .scaleAspectFill
                view.image = hash.flatMap { Thumbhash.image(base64: $0) }
                let fade = CAGradientLayer()
                fade.frame = view.bounds
                fade.colors = [UIColor.white.cgColor, UIColor.white.cgColor, UIColor.clear.cgColor]
                fade.locations = [0, 0.5, 1]
                view.layer.mask = fade
            }
            return view
        }
    }

    /// Nil when the page isn't on screen; All photos then opens the usual way.
    init?(
        assetID: String, from anchor: PhotoFlightAnchor, cornerRadius: CGFloat = 0, leaving: Leaving,
        patience: Duration = .milliseconds(900)
    ) {
        guard let pose = anchor.pose, pose.assetID == assetID, let source = anchor.view, let window = source.window,
            pose.image.size.width > 0, pose.image.size.height > 0
        else { return nil }
        // A photo can be smaller than its place on the page, or partly scrolled away.
        let place = pose.opening ?? source.bounds
        let part = place.intersection(pose.frame).intersection(source.convert(window.bounds, from: window))
        guard !part.isEmpty, let page = window.snapshotView(afterScreenUpdates: false) else { return nil }
        let start = source.convert(part, to: window)
        self.assetID = assetID
        self.page = page
        stage = UIView(frame: window.bounds)
        stage.accessibilityElementsHidden = true
        page.frame = stage.bounds
        stage.addSubview(page)

        page.addSubview(leaving.view(frame: source.convert(place, to: window), cornerRadius: cornerRadius))

        photo = UIView(frame: start)
        photo.clipsToBounds = true
        photo.layer.cornerCurve = .continuous
        photo.layer.cornerRadius = cornerRadius
        picture = UIImageView(image: pose.image)
        picture.frame = pose.frame.offsetBy(dx: -part.minX, dy: -part.minY)
        photo.addSubview(picture)
        // The text over the photo stays behind: it fades as the photo lifts off.
        caption = window.resizableSnapshotView(from: start, afterScreenUpdates: false, withCapInsets: .zero)
        if let caption {
            caption.frame = photo.bounds
            caption.autoresizingMask = [.flexibleWidth, .flexibleHeight]
            photo.addSubview(caption)
        }
        stage.addSubview(photo)
        window.addSubview(stage)

        timeout = Task { [weak self] in
            try? await Task.sleep(for: patience)
            guard !Task.isCancelled else { return }
            self?.giveUp()
        }
    }

    /// Flies into `cell`, which stays empty until the photo is there.
    func land(in cell: LibraryCell) {
        guard !isOver else { return }
        isOver = true
        timeout?.cancel()
        let target = cell.convert(cell.bounds, to: stage)
        cell.waitsForPhoto = true
        UIView.animate(withDuration: 0.12) { self.caption?.alpha = 0 }
        UIView.animate(withDuration: 0.32, delay: 0, options: .curveEaseOut) { self.page.alpha = 0 }
        let flight = UIViewPropertyAnimator(duration: 0.5, dampingRatio: 0.84) {
            self.photo.frame = target
            self.photo.layer.cornerRadius = cell.tileRadius
            self.picture.frame = SpinProjector.fillRect(
                image: self.picture.image?.size ?? target.size,
                in: CGRect(origin: .zero, size: target.size))
        }
        flight.addCompletion { _ in
            // The tile may have been reused for another photo meanwhile; then it is already visible.
            cell.waitsForPhoto = false
            UIView.animate(withDuration: 0.12) {
                self.photo.alpha = 0
            } completion: { _ in
                self.stage.removeFromSuperview()
            }
        }
        flight.startAnimation()
    }

    /// The grid couldn't show the tile in time.
    func giveUp() {
        guard !isOver else { return }
        isOver = true
        timeout?.cancel()
        UIView.animate(withDuration: 0.25) {
            self.stage.alpha = 0
        } completion: { _ in
            self.stage.removeFromSuperview()
        }
    }
}

extension Router {
    /// Opens All photos on `asset`, which flies there from the page. When it can't fly (its picture or its month isn't
    /// loaded, or Reduce Motion is on) the page opens as usual and the tile points itself out.
    func flyToAllPhotos(
        _ asset: Asset, from anchor: PhotoFlightAnchor, cornerRadius: CGFloat = 0, leaving: PhotoFlight.Leaving,
        timeline: TimelineStore, reduceMotion: Bool
    ) {
        if !reduceMotion, timeline.bucket(containing: asset.id) != nil,
            let flight = PhotoFlight(assetID: asset.id, from: anchor, cornerRadius: cornerRadius, leaving: leaving)
        {
            openAllPhotos(at: asset, flying: flight)
        } else {
            withAnimation(reduceMotion ? Motion.fade : Motion.snappy) { openAllPhotos(at: asset) }
        }
    }
}

extension View {
    /// Simulator testing: `-debugFlight YES` taps the page's All photos button once, by itself.
    func debugFlight(_ open: @escaping () -> Void) -> some View {
        #if DEBUG
            task {
                guard UserDefaults.standard.bool(forKey: "debugFlight") else { return }
                try? await Task.sleep(for: .seconds(6))
                guard !Task.isCancelled, !DebugFlight.done else { return }
                DebugFlight.done = true
                open()
            }
        #else
            self
        #endif
    }
}

#if DEBUG
    @MainActor private enum DebugFlight { static var done = false }
#endif
