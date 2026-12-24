import UIKit

/// The faces to keep in view in Daydream's photos: the picked people, or else everyone in the foreground.
struct DaydreamFaces {
    let store: PeopleStore
    let people: [String]

    func known(in photo: String) async -> [CGRect] { await store.faceBoxes(in: photo, for: people) }

    /// Vision can't tell who is who, so it only fills in when the server knows nothing.
    static func choose(_ known: [CGRect], in image: UIImage) async -> [CGRect] {
        guard known.isEmpty else { return known }
        return DaydreamFraming.foreground(await FaceAligner.faces(in: image))
    }
}
