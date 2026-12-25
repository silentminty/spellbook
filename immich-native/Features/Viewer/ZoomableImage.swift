import SwiftUI
import UIKit

/// Pinch/double-tap zoom over a UIScrollView. Zoom 1 = aspect fit, for every
/// photo including panoramas (pinch in to pan them, like Apple Photos).
/// `onZoomActive(true)` fires as soon as a pinch or double-tap zoom starts, and
/// `onZoomActive(false)` once the zoom settles back at the resting scale.
struct ZoomableImage: UIViewRepresentable {
    let image: UIImage
    var onZoom: (CGFloat) -> Void = { _ in }
    var onZoomActive: (Bool) -> Void = { _ in }
    /// (unit point in the image, began) — `began == false` when the press ends.
    var onLongPress: ((CGPoint, Bool) -> Void)? = nil
    var onTap: (() -> Void)? = nil

    func makeUIView(context: Context) -> ZoomScrollView {
        let v = ZoomScrollView()
        v.onZoom = onZoom
        v.onZoomActive = onZoomActive
        v.onLongPress = onLongPress
        v.onTap = onTap
        v.set(image)
        return v
    }

    func updateUIView(_ v: ZoomScrollView, context: Context) {
        v.onZoom = onZoom
        v.onZoomActive = onZoomActive
        v.onLongPress = onLongPress
        v.onTap = onTap
        if v.imageView.image !== image { v.set(image) }
    }
}

final class ZoomScrollView: UIScrollView, UIScrollViewDelegate {
    let imageView = UIImageView()
    var onZoom: (CGFloat) -> Void = { _ in }
    var onZoomActive: (Bool) -> Void = { _ in }
    var onLongPress: ((CGPoint, Bool) -> Void)?
    var onTap: (() -> Void)?
    private var lastBounds: CGSize = .zero
    /// The resting zoom (aspect fit).
    private let restScale: CGFloat = 1

    override init(frame: CGRect) {
        super.init(frame: frame)
        delegate = self
        showsVerticalScrollIndicator = false
        showsHorizontalScrollIndicator = false
        decelerationRate = .fast
        isDirectionalLockEnabled = true
        contentInsetAdjustmentBehavior = .never
        bouncesZoom = true
        minimumZoomScale = 1
        maximumZoomScale = 6
        backgroundColor = .clear
        imageView.contentMode = .scaleAspectFit
        imageView.isUserInteractionEnabled = true
        imageView.accessibilityIgnoresInvertColors = true
        addSubview(imageView)
        let dt = UITapGestureRecognizer(target: self, action: #selector(doubleTap(_:)))
        dt.numberOfTapsRequired = 2
        addGestureRecognizer(dt)
        let st = UITapGestureRecognizer(target: self, action: #selector(singleTap))
        st.require(toFail: dt)
        addGestureRecognizer(st)
        let lp = UILongPressGestureRecognizer(target: self, action: #selector(longPress(_:)))
        lp.minimumPressDuration = 0.45
        imageView.addGestureRecognizer(lp)
    }

    required init?(coder: NSCoder) { fatalError() }

    func set(_ image: UIImage) {
        let sameAspect =
            imageView.image.map {
                abs($0.size.width / max(1, $0.size.height) - image.size.width / max(1, image.size.height)) < 0.01
            } ?? false
        imageView.image = image
        if !sameAspect { layoutImage(force: true) }
        // Allow zooming to full pixel resolution (at least 3×).
        let fit = fittedSize()
        if fit.width > 0 {
            let pixelScale = image.size.width * image.scale / (fit.width * UIScreen.main.scale)
            maximumZoomScale = max(3, min(12, pixelScale * 2))
        }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        if bounds.size != lastBounds { layoutImage(force: false) }
        centerImage()
    }

    private func fittedSize() -> CGSize {
        guard let img = imageView.image, img.size.width > 0, img.size.height > 0, bounds.width > 0 else { return .zero }
        let s = min(bounds.width / img.size.width, bounds.height / img.size.height)
        return CGSize(width: img.size.width * s, height: img.size.height * s)
    }

    private func layoutImage(force: Bool) {
        lastBounds = bounds.size
        let fit = fittedSize()
        guard fit.width > 0 else { return }
        zoomScale = 1
        imageView.frame = CGRect(origin: .zero, size: fit)
        contentSize = fit
        centerImage()
    }

    private func centerImage() {
        let dx = max(0, (bounds.width - contentSize.width) / 2)
        let dy = max(0, (bounds.height - contentSize.height) / 2)
        contentInset = UIEdgeInsets(top: dy, left: dx, bottom: dy, right: dx)
    }

    func viewForZooming(in scrollView: UIScrollView) -> UIView? { imageView }

    func scrollViewDidZoom(_ scrollView: UIScrollView) {
        centerImage()
        onZoom(zoomScale / restScale)
    }

    func scrollViewWillBeginZooming(_ scrollView: UIScrollView, with view: UIView?) {
        onZoomActive(true)
    }

    func scrollViewDidEndZooming(_ scrollView: UIScrollView, with view: UIView?, atScale scale: CGFloat) {
        settleIfAtRest()
    }

    /// Reports the end of a zoom once the scale is back at rest.
    private func settleIfAtRest() {
        if zoomScale <= restScale * 1.02 { onZoomActive(false) }
    }

    @objc private func doubleTap(_ g: UITapGestureRecognizer) {
        if zoomScale > restScale * 1.05 {
            setZoomScale(restScale, animated: true)
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { [weak self] in self?.settleIfAtRest() }
        } else {
            onZoomActive(true)
            let p = g.location(in: imageView)
            let scale = min(maximumZoomScale, restScale * 2.5)
            let w = bounds.width / scale, h = bounds.height / scale
            zoom(to: CGRect(x: p.x - w / 2, y: p.y - h / 2, width: w, height: h), animated: true)
        }
    }

    @objc private func singleTap() { onTap?() }

    @objc private func longPress(_ g: UILongPressGestureRecognizer) {
        guard imageView.bounds.width > 0 else { return }
        let p = g.location(in: imageView)
        let unit = CGPoint(x: p.x / imageView.bounds.width, y: p.y / imageView.bounds.height)
        switch g.state {
        case .began: onLongPress?(unit, true)
        case .ended, .cancelled, .failed: onLongPress?(unit, false)
        default: break
        }
    }
}
