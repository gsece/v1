import UIKit
import simd

/// DESIGN 3.4 stage 3 — dominant color per hold via k-means over a
/// downsampled crop of the detection box. Classical CV, no ML. The result is
/// display metadata only (DESIGN 2.2 note).
enum ColorAnalysis {
    static func dominantColor(in image: CGImage, box: CGRect) -> HoldColor {
        let pixels = samplePixels(in: image, box: box)
        guard let rgb = kMeansDominant(pixels, k: 3) else { return .unknown }
        return HoldColor(red: rgb.x, green: rgb.y, blue: rgb.z, name: name(r: rgb.x, g: rgb.y, b: rgb.z))
    }

    private static func samplePixels(in image: CGImage, box: CGRect, side: Int = 24) -> [SIMD3<Double>] {
        let width = CGFloat(image.width)
        let height = CGFloat(image.height)
        let pixelRect = CGRect(
            x: box.minX * width,
            y: box.minY * height,
            width: box.width * width,
            height: box.height * height
        )
        .intersection(CGRect(x: 0, y: 0, width: width, height: height))
        .integral

        guard pixelRect.width >= 1, pixelRect.height >= 1,
              let crop = image.cropping(to: pixelRect),
              let colorSpace = CGColorSpace(name: CGColorSpace.sRGB) else {
            return []
        }

        var buffer = [UInt8](repeating: 0, count: side * side * 4)
        let drawn = buffer.withUnsafeMutableBytes { raw -> Bool in
            guard let context = CGContext(
                data: raw.baseAddress,
                width: side,
                height: side,
                bitsPerComponent: 8,
                bytesPerRow: side * 4,
                space: colorSpace,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            ) else { return false }
            context.interpolationQuality = .medium
            context.draw(crop, in: CGRect(x: 0, y: 0, width: side, height: side))
            return true
        }
        guard drawn else { return [] }

        var pixels: [SIMD3<Double>] = []
        pixels.reserveCapacity(side * side)
        for i in stride(from: 0, to: buffer.count, by: 4) {
            pixels.append(SIMD3(
                Double(buffer[i]) / 255,
                Double(buffer[i + 1]) / 255,
                Double(buffer[i + 2]) / 255
            ))
        }
        return pixels
    }

    private static func kMeansDominant(_ pixels: [SIMD3<Double>], k: Int, iterations: Int = 8) -> SIMD3<Double>? {
        guard !pixels.isEmpty else { return nil }
        guard pixels.count >= k else { return pixels.first }

        var centroids: [SIMD3<Double>] = (0..<k).map { pixels[$0 * pixels.count / k] }
        var assignments = [Int](repeating: 0, count: pixels.count)

        for _ in 0..<iterations {
            for (i, pixel) in pixels.enumerated() {
                var best = 0
                var bestDistance = Double.infinity
                for (j, centroid) in centroids.enumerated() {
                    let distance = simd_length_squared(pixel - centroid)
                    if distance < bestDistance {
                        bestDistance = distance
                        best = j
                    }
                }
                assignments[i] = best
            }
            var sums = [SIMD3<Double>](repeating: .zero, count: k)
            var counts = [Int](repeating: 0, count: k)
            for (i, pixel) in pixels.enumerated() {
                sums[assignments[i]] += pixel
                counts[assignments[i]] += 1
            }
            for j in 0..<k where counts[j] > 0 {
                centroids[j] = sums[j] / Double(counts[j])
            }
        }

        var counts = [Int](repeating: 0, count: k)
        for assignment in assignments { counts[assignment] += 1 }
        let dominant = counts.enumerated().max { $0.element < $1.element }?.offset ?? 0
        return centroids[dominant]
    }

    /// Nearest human-readable color name, via HSB buckets.
    static func name(r: Double, g: Double, b: Double) -> String {
        var hue: CGFloat = 0
        var saturation: CGFloat = 0
        var brightness: CGFloat = 0
        UIColor(red: r, green: g, blue: b, alpha: 1)
            .getHue(&hue, saturation: &saturation, brightness: &brightness, alpha: nil)

        if brightness < 0.16 { return "black" }
        if saturation < 0.15 { return brightness > 0.75 ? "white" : "gray" }

        let degrees = hue * 360
        switch degrees {
        case ..<15: return "red"
        case ..<45: return brightness < 0.55 ? "brown" : "orange"
        case ..<70: return "yellow"
        case ..<165: return "green"
        case ..<200: return "teal"
        case ..<260: return "blue"
        case ..<300: return "purple"
        case ..<345: return "pink"
        default: return "red"
        }
    }
}
