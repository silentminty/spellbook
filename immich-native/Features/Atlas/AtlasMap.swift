import MapKit
import UIKit

/// Fills the page behind the lights. MapKit owns its attribution and Legal link; a bottom layout
/// margin lifts them above the orbs, and the camera fits the part of the page above that margin.
final class AtlasMap: UIView, MKMapViewDelegate {
    let map = MKMapView()
    private let dimmer = UIView()
    private var hasTiles = false
    private var opacity = 0.0
    private var lastRect: CGRect?

    static let attributionHeight: CGFloat = 34
    static let attributionWidth: CGFloat = 110

    override init(frame: CGRect) {
        super.init(frame: frame)
        let configuration = MKStandardMapConfiguration(elevationStyle: .flat, emphasisStyle: .muted)
        configuration.pointOfInterestFilter = .excludingAll
        configuration.showsTraffic = false
        map.preferredConfiguration = configuration
        map.overrideUserInterfaceStyle = .dark
        map.insetsLayoutMarginsFromSafeArea = false
        map.layoutMargins = .zero
        map.isScrollEnabled = false
        map.isZoomEnabled = false
        map.isRotateEnabled = false
        map.isPitchEnabled = false
        map.showsCompass = false
        map.showsScale = false
        map.selectableMapFeatures = []
        map.delegate = self
        addSubview(map)
        dimmer.backgroundColor = UIColor.black.withAlphaComponent(0.35)
        dimmer.isUserInteractionEnabled = false
        addSubview(dimmer)
        alpha = 0
    }

    required init?(coder: NSCoder) { nil }

    override func layoutSubviews() {
        super.layoutSubviews()
        map.frame = bounds
        dimmer.frame = bounds
    }

    /// Taps on Apple's label go to the map, which opens the Legal page; all other touches belong to the Atlas gestures.
    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        let bottom = bounds.maxY - map.layoutMargins.bottom
        guard point.x <= map.safeAreaInsets.left + Self.attributionWidth, point.y <= bottom + 5, point.y >= bottom - 39
        else { return nil }
        return super.hitTest(point, with: event)
    }

    var coversPage: Bool { alpha == 1 }

    func display(page: AtlasPage, camera: AtlasCamera, bottomInset: CGFloat) {
        opacity = AtlasPage.mapOpacity(at: camera.scale)
        if frame != page.bounds || map.layoutMargins.bottom != bottomInset {
            frame = page.bounds
            map.layoutMargins = UIEdgeInsets(top: 0, left: 0, bottom: bottomInset, right: 0)
            lastRect = nil
            layoutIfNeeded()
        }
        let fitted = CGRect(x: 0, y: 0, width: bounds.width, height: bounds.height - bottomInset)
        guard opacity > 0, fitted.width > 0, fitted.height > 0 else {
            alpha = 0
            return
        }
        let rect = page.mapRect(in: fitted, camera: camera)
        if lastRect != rect {
            let world = MKMapSize.world.width
            map.setVisibleMapRect(
                MKMapRect(
                    x: rect.minX * world, y: rect.minY * world,
                    width: rect.width * world, height: rect.height * world),
                edgePadding: .zero, animated: false)
            lastRect = rect
        }
        updateOpacity()
    }

    func mapViewDidFailLoadingMap(_ mapView: MKMapView, withError error: any Error) {
        hasTiles = false
        updateOpacity()
    }

    func mapViewDidFinishRenderingMap(_ mapView: MKMapView, fullyRendered: Bool) {
        guard fullyRendered, !hasTiles else { return }
        hasTiles = true
        // The page may have stopped here already, on its way to a photo's place.
        UIView.animate(withDuration: 0.35, delay: 0, options: .allowUserInteraction) { self.updateOpacity() }
    }

    private func updateOpacity() {
        alpha = hasTiles ? opacity : 0
        accessibilityElementsHidden = alpha <= 0.01
    }
}
