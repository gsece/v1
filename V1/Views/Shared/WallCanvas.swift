import SwiftUI

extension CGRect {
    /// Maps a normalized rect into display coordinates.
    func scaled(to size: CGSize) -> CGRect {
        CGRect(x: minX * size.width, y: minY * size.height, width: width * size.width, height: height * size.height)
    }
}

func aspectFitSize(of imageSize: CGSize, in container: CGSize) -> CGSize {
    guard imageSize.width > 0, imageSize.height > 0, container.width > 0, container.height > 0 else {
        return .zero
    }
    let scale = min(container.width / imageSize.width, container.height / imageSize.height)
    return CGSize(width: imageSize.width * scale, height: imageSize.height * scale)
}

/// Pinch-to-zoom + pan container. Zoom is how dense/overlapping holds get
/// disambiguated (DESIGN 5, hold hit-testing).
struct ZoomableView<Content: View>: View {
    var doubleTapToReset = true
    let content: Content

    @State private var scale: CGFloat = 1
    @State private var steadyScale: CGFloat = 1
    @State private var offset: CGSize = .zero
    @State private var steadyOffset: CGSize = .zero

    init(doubleTapToReset: Bool = true, @ViewBuilder content: () -> Content) {
        self.doubleTapToReset = doubleTapToReset
        self.content = content()
    }

    var body: some View {
        let zoomable = content
            .scaleEffect(scale)
            .offset(offset)
            // `.simultaneousGesture`, not `.gesture` — the latter claims the
            // touch at this (ancestor) level and can suppress the tap
            // gesture WallCanvas defines further down for hold hit-testing.
            .simultaneousGesture(magnify.simultaneously(with: pan))
        Group {
            if doubleTapToReset {
                zoomable.onTapGesture(count: 2) {
                    withAnimation(.spring(duration: 0.3)) { reset() }
                }
            } else {
                zoomable
            }
        }
    }

    private var magnify: some Gesture {
        MagnifyGesture()
            .onChanged { value in
                scale = min(max(steadyScale * value.magnification, 1), 8)
            }
            .onEnded { _ in
                steadyScale = scale
                if scale <= 1.01 {
                    withAnimation(.spring(duration: 0.3)) { reset() }
                }
            }
    }

    private var pan: some Gesture {
        DragGesture(minimumDistance: 12)
            .onChanged { value in
                guard scale > 1 else { return }
                offset = CGSize(
                    width: steadyOffset.width + value.translation.width,
                    height: steadyOffset.height + value.translation.height
                )
            }
            .onEnded { _ in
                steadyOffset = offset
            }
    }

    private func reset() {
        scale = 1
        steadyScale = 1
        offset = .zero
        steadyOffset = .zero
    }
}

/// Displays the wall image aspect-fit and hosts an overlay built in the
/// displayed image's coordinate space. Taps are reported normalized (0…1).
struct WallCanvas<Overlay: View>: View {
    let image: UIImage
    var onTap: ((CGPoint) -> Void)?
    private let overlay: (CGSize) -> Overlay

    static var coordinateSpaceName: String { "wallCanvas" }

    init(image: UIImage, onTap: ((CGPoint) -> Void)? = nil, @ViewBuilder overlay: @escaping (CGSize) -> Overlay) {
        self.image = image
        self.onTap = onTap
        self.overlay = overlay
    }

    var body: some View {
        GeometryReader { geometry in
            let fitted = aspectFitSize(of: image.size, in: geometry.size)
            ZStack(alignment: .topLeading) {
                Image(uiImage: image)
                    .resizable()
                    .interpolation(.high)
                overlay(fitted)
            }
            .frame(width: fitted.width, height: fitted.height)
            .contentShape(Rectangle())
            .onTapGesture { location in
                guard fitted.width > 0, fitted.height > 0 else { return }
                onTap?(CGPoint(x: location.x / fitted.width, y: location.y / fitted.height))
            }
            .coordinateSpace(name: Self.coordinateSpaceName)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }
}

/// Nearest-center hit-testing (DESIGN 5): a tap resolves to the closest hold
/// center within a threshold scaled by the hold's own size.
func nearestHold(at point: CGPoint, in holds: [Hold]) -> Hold? {
    var best: (hold: Hold, distance: CGFloat)?
    for hold in holds {
        let center = hold.position
        let distance = hypot(point.x - center.x, point.y - center.y)
        let threshold = max(0.035, hypot(hold.width, hold.height) * 0.75)
        if distance <= threshold, distance < (best?.distance ?? .infinity) {
            best = (hold, distance)
        }
    }
    return best?.hold
}
