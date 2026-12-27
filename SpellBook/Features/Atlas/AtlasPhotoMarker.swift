import UIKit

/// A reusable marker whose center and opacity follow the camera independently of its thumbnail load.
final class AtlasPhotoMarker: UIView {
    private let ring = UIView()
    private let picture = UIImageView()
    private let place = UILabel()
    private let badge = UILabel()
    private var assetID: String?
    private var requested = false
    private var request: Task<Void, Never>?

    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
        accessibilityElementsHidden = true
        ring.backgroundColor = AtlasBackdrop.sky
        ring.layer.shadowColor = UIColor(red: 1, green: 190 / 255, blue: 100 / 255, alpha: 1).cgColor
        ring.layer.shadowOpacity = 0.6
        ring.layer.shadowRadius = 9
        ring.layer.shadowOffset = .zero
        picture.contentMode = .scaleAspectFill
        picture.clipsToBounds = true
        picture.layer.borderColor = UIColor(red: 1, green: 227 / 255, blue: 176 / 255, alpha: 1).cgColor
        picture.layer.borderWidth = 1.5
        addSubview(ring)
        ring.addSubview(picture)

        place.font = .systemFont(ofSize: 13, weight: .semibold)
        place.textColor = .white
        place.adjustsFontSizeToFitWidth = true
        place.minimumScaleFactor = 0.8
        place.lineBreakMode = .byTruncatingTail
        place.textAlignment = .center
        place.shadowColor = .black
        place.shadowOffset = CGSize(width: 0, height: 1)
        addSubview(place)

        badge.font = .monospacedDigitSystemFont(ofSize: 11, weight: .bold)
        badge.textColor = AtlasBackdrop.sky
        badge.backgroundColor = UIColor(red: 1, green: 217 / 255, blue: 160 / 255, alpha: 1)
        badge.textAlignment = .center
        badge.clipsToBounds = true
        badge.layer.cornerRadius = 9
        badge.isHidden = true
        addSubview(badge)
    }

    required init?(coder: NSCoder) { nil }

    func update(_ photo: Atlas.RoundPhoto, pipeline: ImagePipeline, load: Bool) {
        let diameter = photo.diameter
        updatePicture(photo.asset, diameter: diameter, pipeline: pipeline, load: load)
        place.text = photo.place
        place.frame = CGRect(x: (diameter - 146) / 2, y: diameter + 3, width: 146, height: 16)
        badge.text = photo.badge
        badge.isHidden = photo.badge == nil
        // Centered on the rim, up and to the right.
        let width = max(18, ceil(badge.intrinsicContentSize.width) + 10)
        let rim = diameter / 2 * (1 + 0.5.squareRoot())
        badge.frame = CGRect(x: rim - 9, y: diameter - rim - 9, width: width, height: 18)
    }

    private func updatePicture(_ asset: Asset, diameter: Double, pipeline: ImagePipeline, load: Bool) {
        if assetID != asset.id {
            cancel()
            assetID = asset.id
            picture.image = asset.thumbhash.flatMap { LibraryThumbhashCache.image($0) }
        }

        ring.frame = CGRect(x: 0, y: 0, width: diameter, height: diameter)
        ring.layer.cornerRadius = diameter / 2
        ring.layer.shadowPath = CGPath(ellipseIn: ring.bounds, transform: nil)
        picture.frame = ring.bounds
        picture.layer.cornerRadius = diameter / 2

        guard load, !requested else { return }
        requested = true
        let id = asset.id
        request = Task { [weak self] in
            let image = try? await pipeline.image(id, .thumbnail, maxPixel: 208)
            guard !Task.isCancelled, let self, self.assetID == id else { return }
            guard let image else {
                // Try again the next time the earth comes to rest.
                self.requested = false
                return
            }
            self.picture.image = image
        }
    }

    func cancel() {
        request?.cancel()
        request = nil
        requested = false
    }
}
