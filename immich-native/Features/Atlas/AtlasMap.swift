import MapKit
import UIKit

/// MapKit owns its attribution and Legal link. The map's frame ends above the orbs, and
/// its camera fits the corresponding portion of the Atlas projection.
final class AtlasMap: UIView, MKMapViewDelegate {
    private let map = MKMapView()
    private let dimmer = UIView()
    private var hasTiles = false
    private var opacity = 0.0
    private var lastRect: CGRect?

    static let attributionHeight: CGFloat = 34

    override init(frame: CGRect) {
        super.init(frame: frame)
        let configuration = MKStandardMapConfiguration(elevationStyle: .flat, emphasisStyle: .muted)
        configuration.pointOfInterestFilter = .excludingAll
        configuration.showsTraffic = false
        map.preferredConfiguration = configuration
        map.overrideUserInterfaceStyle = .dark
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
        let mask = CAGradientLayer()
        mask.frame = bounds
        let end = max(0, 1 - Self.attributionHeight / max(1, bounds.height))
        mask.colors = [UIColor.black.cgColor, UIColor.black.cgColor, UIColor.clear.cgColor]
        mask.locations = [0, NSNumber(value: max(0, end - 0.03)), NSNumber(value: end)]
        dimmer.layer.mask = mask
    }

    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        guard point.y >= bounds.maxY - Self.attributionHeight else { return nil }
        return super.hitTest(point, with: event)
    }

    func display(page: AtlasPage, camera: AtlasCamera, in frame: CGRect) {
        opacity = AtlasPage.mapOpacity(at: camera.scale)
        if self.frame != frame {
            self.frame = frame
            layoutIfNeeded()
        }
        guard opacity > 0, frame.width > 0, frame.height > 0 else {
            alpha = 0
            return
        }
        let rect = page.mapRect(in: frame, camera: camera)
        if lastRect != rect {
            let world = MKMapSize.world.width
            map.setVisibleMapRect(MKMapRect(x: rect.minX * world, y: rect.minY * world,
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
        updateOpacity()
    }

    private func updateOpacity() {
        alpha = hasTiles ? opacity : 0
        accessibilityElementsHidden = alpha <= 0.01
    }
}
