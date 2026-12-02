import UIKit
import Vision
import CoreImage

/// Wall corners in normalized image coordinates (top-left origin, 0…1).
struct Quad: Equatable {
    var topLeft: CGPoint
    var topRight: CGPoint
    var bottomRight: CGPoint
    var bottomLeft: CGPoint

    /// The full photo — flattening with this quad is a no-op ("photo is
    /// already square-on").
    static let identity = Quad(
        topLeft: CGPoint(x: 0, y: 0),
        topRight: CGPoint(x: 1, y: 0),
        bottomRight: CGPoint(x: 1, y: 1),
        bottomLeft: CGPoint(x: 0, y: 1)
    )

    /// Starting point for manual adjustment when auto-detection fails.
    static let defaultInset = Quad(
        topLeft: CGPoint(x: 0.06, y: 0.06),
        topRight: CGPoint(x: 0.94, y: 0.06),
        bottomRight: CGPoint(x: 0.94, y: 0.94),
        bottomLeft: CGPoint(x: 0.06, y: 0.94)
    )

    var isIdentity: Bool { self == .identity }

    func point(at index: Int) -> CGPoint {
        switch index {
        case 0: topLeft
        case 1: topRight
        case 2: bottomRight
        default: bottomLeft
        }
    }

    mutating func setPoint(_ point: CGPoint, at index: Int) {
        switch index {
        case 0: topLeft = point
        case 1: topRight = point
        case 2: bottomRight = point
        default: bottomLeft = point
        }
    }
}

extension Quad {
    /// Vision uses a bottom-left origin; the app uses top-left throughout.
    init(vision observation: VNRectangleObservation) {
        self.init(
            topLeft: CGPoint(x: observation.topLeft.x, y: 1 - observation.topLeft.y),
            topRight: CGPoint(x: observation.topRight.x, y: 1 - observation.topRight.y),
            bottomRight: CGPoint(x: observation.bottomRight.x, y: 1 - observation.bottomRight.y),
            bottomLeft: CGPoint(x: observation.bottomLeft.x, y: 1 - observation.bottomLeft.y)
        )
    }
}

/// Wall detection and flattening — classical CV, no ML. A single homography
/// flattens any one plane regardless of tilt (decision D4); the manual
/// corner-adjust UI is the required
/// fallback when auto-detection fails (more likely at steep angles).
enum PerspectiveCorrector {
    // Shared across calls — a Metal-backed CIContext is expensive to spin up
    // and tear down repeatedly across a scanning session.
    private static let ciContext = CIContext()

    static func detectWallQuad(in image: UIImage) async -> Quad? {
        guard let cgImage = image.orientedUp.cgImage else { return nil }
        return await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                let request = VNDetectRectanglesRequest()
                request.minimumAspectRatio = 0.3
                request.maximumAspectRatio = 1.0
                request.minimumSize = 0.4
                request.minimumConfidence = 0.5
                request.quadratureTolerance = 25
                request.maximumObservations = 1
                let handler = VNImageRequestHandler(cgImage: cgImage)
                do {
                    try handler.perform([request])
                    if let observation = request.results?.first {
                        continuation.resume(returning: Quad(vision: observation))
                    } else {
                        continuation.resume(returning: nil)
                    }
                } catch {
                    continuation.resume(returning: nil)
                }
            }
        }
    }

    /// Warps the photo so the quad becomes the full frame — the flat,
    /// front-on wall image the app uses directly (decision D3).
    static func flatten(_ image: UIImage, quad: Quad) -> UIImage? {
        let upright = image.orientedUp
        guard let cgImage = upright.cgImage else { return nil }
        if quad.isIdentity { return upright }

        let ciImage = CIImage(cgImage: cgImage)
        let width = ciImage.extent.width
        let height = ciImage.extent.height
        func ciPoint(_ p: CGPoint) -> CIVector {
            CIVector(x: p.x * width, y: (1 - p.y) * height)
        }

        guard let filter = CIFilter(name: "CIPerspectiveCorrection") else { return nil }
        filter.setValue(ciImage, forKey: kCIInputImageKey)
        filter.setValue(ciPoint(quad.topLeft), forKey: "inputTopLeft")
        filter.setValue(ciPoint(quad.topRight), forKey: "inputTopRight")
        filter.setValue(ciPoint(quad.bottomRight), forKey: "inputBottomRight")
        filter.setValue(ciPoint(quad.bottomLeft), forKey: "inputBottomLeft")

        guard let output = filter.outputImage else { return nil }
        guard let corrected = ciContext.createCGImage(output, from: output.extent) else { return nil }
        return UIImage(cgImage: corrected)
    }
}
