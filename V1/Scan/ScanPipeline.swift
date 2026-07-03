import UIKit

/// Orchestrates DESIGN 3.4 stages 2–3 on the perspective-corrected image:
/// hold detection (Core ML detector or fallback) followed by per-hold feature
/// extraction (dominant color, size category, position).
enum ScanPipeline {
    static func detectHolds(in correctedImage: UIImage) async throws -> (holds: [DetectedHold], detectorName: String) {
        guard let cgImage = correctedImage.orientedUp.cgImage else {
            return ([], "none")
        }
        let detector = HoldDetectionService.makeDetector()
        let boxes = try await detector.detectHoldBoxes(in: cgImage)
        let holds = await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                continuation.resume(returning: extractFeatures(boxes: boxes, image: cgImage))
            }
        }
        return (holds, detector.sourceName)
    }

    static func extractFeatures(boxes: [CGRect], image: CGImage) -> [DetectedHold] {
        // Each iteration allocates a CGContext + pixel buffer for k-means
        // color sampling (up to ~350 holds); autoreleasepool drains those
        // per-hold instead of letting them all pile up until the map ends.
        boxes.map { box in
            autoreleasepool {
                DetectedHold(
                    box: box,
                    color: ColorAnalysis.dominantColor(in: image, box: box),
                    size: sizeCategory(for: box)
                )
            }
        }
    }

    /// Re-derives color and size after manual edits (added/moved/resized
    /// holds), preserving hold identity.
    static func refreshFeatures(for holds: [DetectedHold], image: UIImage) -> [DetectedHold] {
        guard let cgImage = image.orientedUp.cgImage else { return holds }
        return holds.map { hold in
            autoreleasepool {
                var updated = hold
                updated.color = ColorAnalysis.dominantColor(in: cgImage, box: hold.box)
                updated.size = sizeCategory(for: hold.box)
                return updated
            }
        }
    }

    /// Size category from bounding-box area relative to wall area (DESIGN 3.2).
    static func sizeCategory(for box: CGRect) -> HoldSizeCategory {
        let area = box.width * box.height
        if area < 0.0007 { return .small }
        if area < 0.003 { return .medium }
        return .large
    }
}
