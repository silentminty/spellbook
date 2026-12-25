import UIKit
import Vision

nonisolated enum SpinPhotoClassifier {
    private static let paperLabels: Set<String> = [
        "document", "receipt", "screenshot", "printed_page", "handwriting",
        "whiteboard", "diagram", "map", "book",
    ]
    private static let preferredLabels: Set<String> = [
        "people", "adult", "child", "outdoor", "sky", "mountain", "beach", "forest", "ocean", "sunset_sunrise",
    ]
    private static let paperConfidence: Float = 0.30
    private static let preferredConfidence: Float = 0.30

    /// The pipeline supplies an upright, downsized thumbnail.
    @concurrent static func classify(_ thumbnail: UIImage) async throws -> SpinRules.Classification {
        try Task.checkCancellation()
        guard let image = thumbnail.cgImage else { return .unknown }
        let request = VNClassifyImageRequest()
        try VNImageRequestHandler(cgImage: image, options: [:]).perform([request])
        return classification(for: (request.results ?? []).map { ($0.identifier, $0.confidence) })
    }

    static func classification(for labels: [(identifier: String, confidence: Float)]) -> SpinRules.Classification {
        SpinRules.Classification(
            isPaper: labels.contains { $0.confidence >= paperConfidence && paperLabels.contains($0.identifier) },
            isPreferred: labels.contains {
                $0.confidence >= preferredConfidence && preferredLabels.contains($0.identifier)
            }
        )
    }
}
