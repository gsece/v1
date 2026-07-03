import UIKit

enum ImageStoreError: LocalizedError {
    case encodingFailed

    var errorDescription: String? {
        switch self {
        case .encodingFailed: "Could not encode the wall image."
        }
    }
}

/// Wall images live as files in Application Support, referenced by file name
/// from the SwiftData store — never as inline blobs (DESIGN 2.3 persistence
/// note, 5 Storage).
enum ImageStore {
    private static let cache = NSCache<NSString, UIImage>()

    /// Long-edge cap the wall-image pipeline works at end-to-end — roughly
    /// 12MP for a typical 4:3 photo. Camera capture targets this same value
    /// (see CameraController) so we never decode a larger image than we're
    /// about to keep.
    static let workingMaxDimension: CGFloat = 4096

    static var directory: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        let dir = base.appendingPathComponent("WallImages", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    static func url(for fileName: String) -> URL {
        directory.appendingPathComponent(fileName)
    }

    /// Saves as JPEG, capping the long edge so files stay in the ~2–5 MB range
    /// while keeping enough resolution to zoom in on individual holds.
    static func save(_ image: UIImage, maxDimension: CGFloat = workingMaxDimension) throws -> String {
        let prepared = image.scaledDown(maxDimension: maxDimension)
        guard let data = prepared.jpegData(compressionQuality: 0.85) else {
            throw ImageStoreError.encodingFailed
        }
        let fileName = UUID().uuidString + ".jpg"
        try data.write(to: url(for: fileName), options: .atomic)
        return fileName
    }

    static func load(_ fileName: String) -> UIImage? {
        if let cached = cache.object(forKey: fileName as NSString) { return cached }
        guard let image = UIImage(contentsOfFile: url(for: fileName).path) else { return nil }
        cache.setObject(image, forKey: fileName as NSString)
        return image
    }

    static func imageData(_ fileName: String) -> Data? {
        try? Data(contentsOf: url(for: fileName))
    }

    static func delete(_ fileName: String) {
        cache.removeObject(forKey: fileName as NSString)
        try? FileManager.default.removeItem(at: url(for: fileName))
    }
}

extension UIImage {
    /// Re-renders so the pixel data matches the display orientation (camera
    /// photos often carry EXIF rotation that Vision/Core Image ignore).
    var orientedUp: UIImage {
        if imageOrientation == .up, scale == 1, cgImage != nil { return self }
        let pixelSize = CGSize(width: size.width * scale, height: size.height * scale)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        return UIGraphicsImageRenderer(size: pixelSize, format: format).image { _ in
            draw(in: CGRect(origin: .zero, size: pixelSize))
        }
    }

    func scaledDown(maxDimension: CGFloat) -> UIImage {
        let upright = orientedUp
        let pixelSize = upright.size
        let longEdge = max(pixelSize.width, pixelSize.height)
        guard longEdge > maxDimension else { return upright }
        let factor = maxDimension / longEdge
        let target = CGSize(width: floor(pixelSize.width * factor), height: floor(pixelSize.height * factor))
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        return UIGraphicsImageRenderer(size: target, format: format).image { _ in
            upright.draw(in: CGRect(origin: .zero, size: target))
        }
    }
}
