import UIKit
import Vision
import CoreML

/// A hold candidate produced by the scan pipeline, before it becomes a
/// persisted Hold. Box is normalized with a top-left origin.
struct DetectedHold: Identifiable, Equatable {
    let id: UUID
    var box: CGRect
    var color: HoldColor
    var size: HoldSizeCategory

    init(id: UUID = UUID(), box: CGRect, color: HoldColor = .unknown, size: HoldSizeCategory = .medium) {
        self.id = id
        self.box = box
        self.color = color
        self.size = size
    }
}

protocol HoldDetecting {
    /// Human-readable source shown in the scan-review UI.
    var sourceName: String { get }
    /// Normalized bounding boxes (top-left origin) of detected holds.
    func detectHoldBoxes(in image: CGImage) async throws -> [CGRect]
}

extension CGRect {
    /// Vision boxes use a bottom-left origin; the app uses top-left.
    var fromVisionCoordinates: CGRect {
        CGRect(x: minX, y: 1 - maxY, width: width, height: height)
    }
}

enum HoldDetectionService {
    /// Prefers the custom-trained Core ML object detector (DESIGN 3.2); falls
    /// back to classical contour analysis until a model ships.
    static func makeDetector() -> HoldDetecting {
        MLHoldDetector() ?? ContourHoldDetector()
    }
}

/// Runs the custom-trained Core ML object-detection model (DESIGN 3.2/3.3).
/// Add a Create ML–trained model named `HoldDetector.mlmodel`/`.mlpackage` to
/// the Xcode project (compiled into the bundle as HoldDetector.mlmodelc) and
/// this detector takes over from the fallback automatically.
/// `@unchecked Sendable`: both stored properties are `let` and never mutated
/// after `init`, and `VNCoreMLModel` (not itself Sendable-audited by Apple)
/// is only ever read to build a fresh request/handler pair per call — safe
/// to share across concurrent detection calls despite the compiler not being
/// able to prove it automatically.
final class MLHoldDetector: HoldDetecting, @unchecked Sendable {
    let sourceName = "Core ML model"
    private let model: VNCoreMLModel

    init?() {
        guard let url = Bundle.main.url(forResource: "HoldDetector", withExtension: "mlmodelc"),
              let mlModel = try? MLModel(contentsOf: url),
              let visionModel = try? VNCoreMLModel(for: mlModel) else {
            return nil
        }
        model = visionModel
    }

    func detectHoldBoxes(in image: CGImage) async throws -> [CGRect] {
        try await Task.detached(priority: .userInitiated) { [model] in
            let request = VNCoreMLRequest(model: model)
            request.imageCropAndScaleOption = .scaleFill
            let handler = VNImageRequestHandler(cgImage: image)
            try handler.perform([request])
            return (request.results as? [VNRecognizedObjectObservation] ?? [])
                .filter { $0.confidence > 0.3 }
                .map { $0.boundingBox.fromVisionCoordinates }
        }.value
    }
}

/// Classical-CV stand-in used until the trained model exists. Proposes
/// candidate boxes from image contours; it over- and under-detects, which is
/// exactly why the manual-correction UI is a required feature (DESIGN 2.1) —
/// detection quality is expected to be iterative (DESIGN 3.3).
final class ContourHoldDetector: HoldDetecting {
    let sourceName = "contour analysis (no trained model bundled)"

    func detectHoldBoxes(in image: CGImage) async throws -> [CGRect] {
        try await withCheckedThrowingContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                let request = VNDetectContoursRequest()
                request.contrastAdjustment = 1.5
                request.maximumImageDimension = 1024
                let handler = VNImageRequestHandler(cgImage: image)
                do {
                    try handler.perform([request])
                    guard let observation = request.results?.first else {
                        continuation.resume(returning: [])
                        return
                    }
                    var boxes: [CGRect] = []
                    func walk(_ contours: [VNContour], depth: Int) {
                        for contour in contours {
                            boxes.append(contour.normalizedPath.boundingBoxOfPath.fromVisionCoordinates)
                            if depth < 2 {
                                walk(contour.childContours, depth: depth + 1)
                            }
                        }
                    }
                    walk(observation.topLevelContours, depth: 0)
                    continuation.resume(returning: Self.filterCandidates(boxes))
                } catch {
                    continuation.resume(throwing: error)
                }
            }
        }
    }

    /// Keeps hold-sized, roughly compact boxes and suppresses overlaps.
    private static func filterCandidates(_ boxes: [CGRect]) -> [CGRect] {
        var candidates = boxes.filter { box in
            let area = box.width * box.height
            guard area > 0.00005, area < 0.02 else { return false }
            guard box.width > 0.004, box.height > 0.004 else { return false }
            guard box.width < 0.2, box.height < 0.2 else { return false }
            let aspect = max(box.width / box.height, box.height / box.width)
            return aspect < 4
        }
        candidates.sort { $0.width * $0.height > $1.width * $1.height }

        var kept: [CGRect] = []
        for box in candidates {
            if kept.count >= 350 { break }
            let center = CGPoint(x: box.midX, y: box.midY)
            let overlaps = kept.contains { existing in
                existing.contains(center) || iou(existing, box) > 0.4
            }
            if !overlaps { kept.append(box) }
        }
        return kept
    }

    private static func iou(_ a: CGRect, _ b: CGRect) -> CGFloat {
        let intersection = a.intersection(b)
        guard !intersection.isNull, intersection.width > 0, intersection.height > 0 else { return 0 }
        let overlap = intersection.width * intersection.height
        let union = a.width * a.height + b.width * b.height - overlap
        return union > 0 ? overlap / union : 0
    }
}
