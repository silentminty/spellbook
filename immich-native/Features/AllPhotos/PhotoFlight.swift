import SwiftUI
import UIKit

/// Remembers where a page shows its photo, so the photo can lift off from there.
@MainActor final class PhotoFlightAnchor {
    private(set) weak var view: UIView?
    /// The point of the photo (0 to 1) the page keeps in view when it crops.
    var focus = CGPoint(x: 0.5, y: 0.5)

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

    /// Nil when the page isn't on screen; All photos then opens the usual way.
    init?(assetID: String, image: UIImage, from anchor: PhotoFlightAnchor, cornerRadius: CGFloat, emptyColor: UIColor,
          patience: Duration = .milliseconds(900)) {
        guard let source = anchor.view, let window = source.window, image.size.width > 0, image.size.height > 0,
              source.bounds.width > 0, source.bounds.height > 0,
              let page = window.snapshotView(afterScreenUpdates: false) else { return nil }
        let start = source.convert(source.bounds, to: window)
        self.assetID = assetID
        self.page = page
        stage = UIView(frame: window.bounds)
        stage.accessibilityElementsHidden = true
        page.frame = stage.bounds
        stage.addSubview(page)

        // What the photo leaves behind on the old page.
        let empty = UIView(frame: start)
        empty.backgroundColor = emptyColor
        empty.layer.cornerRadius = cornerRadius
        page.addSubview(empty)

        photo = UIView(frame: start)
        photo.clipsToBounds = true
        photo.layer.cornerCurve = .continuous
        photo.layer.cornerRadius = cornerRadius
        picture = UIImageView(image: image)
        picture.frame = SpinProjector.fillRect(image: image.size, in: photo.bounds, focus: anchor.focus)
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
            self.picture.frame = SpinProjector.fillRect(image: self.picture.image?.size ?? target.size,
                                                        in: CGRect(origin: .zero, size: target.size))
        }
        flight.addCompletion { _ in
            // The tile may have been reused for another photo meanwhile; then it is already visible.
            cell.waitsForPhoto = false
            UIView.animate(withDuration: 0.12) { self.photo.alpha = 0 } completion: { _ in self.stage.removeFromSuperview() }
        }
        flight.startAnimation()
    }

    /// The grid couldn't show the tile in time.
    func giveUp() {
        guard !isOver else { return }
        isOver = true
        timeout?.cancel()
        UIView.animate(withDuration: 0.25) { self.stage.alpha = 0 } completion: { _ in self.stage.removeFromSuperview() }
    }
}
