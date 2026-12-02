import SwiftUI

/// Manual wall-corner adjustment — the required fallback when automatic
/// perspective detection fails (decision D4), and a chance to fine-tune it
/// when it succeeds.
struct CornerAdjustView: View {
    let image: UIImage
    @Binding var quad: Quad
    var autoDetectFailed = false
    var onContinue: () -> Void

    private static let spaceName = "cornerAdjustCanvas"

    var body: some View {
        VStack(spacing: 12) {
            Text(autoDetectFailed
                 ? "Couldn't auto-detect the wall. Drag the corners to match the wall outline."
                 : "Drag the corners so the outline matches the wall.")
                .font(.footnote)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal)

            GeometryReader { geometry in
                let fitted = aspectFitSize(of: image.size, in: geometry.size)
                ZStack(alignment: .topLeading) {
                    Image(uiImage: image)
                        .resizable()
                    QuadOutline(quad: quad, size: fitted)
                    ForEach(0..<4, id: \.self) { index in
                        cornerHandle(index, canvasSize: fitted)
                    }
                }
                .frame(width: fitted.width, height: fitted.height)
                .coordinateSpace(name: Self.spaceName)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }

            HStack {
                Button("Reset") { quad = .defaultInset }
                Spacer()
                Button("Use Full Photo") { quad = .identity }
                Spacer()
                Button("Continue", action: onContinue)
                    .buttonStyle(.borderedProminent)
            }
            .padding()
        }
    }

    private func cornerHandle(_ index: Int, canvasSize: CGSize) -> some View {
        let point = quad.point(at: index)
        return Circle()
            .fill(Color.accentColor.opacity(0.85))
            .frame(width: 28, height: 28)
            .overlay(Circle().stroke(.white, lineWidth: 2))
            .position(x: point.x * canvasSize.width, y: point.y * canvasSize.height)
            .gesture(
                DragGesture(coordinateSpace: .named(Self.spaceName))
                    .onChanged { value in
                        guard canvasSize.width > 0, canvasSize.height > 0 else { return }
                        let normalized = CGPoint(
                            x: min(max(value.location.x / canvasSize.width, 0), 1),
                            y: min(max(value.location.y / canvasSize.height, 0), 1)
                        )
                        quad.setPoint(normalized, at: index)
                    }
            )
    }
}

private struct QuadOutline: View {
    let quad: Quad
    let size: CGSize

    var body: some View {
        Path { path in
            path.move(to: scaled(quad.topLeft))
            path.addLine(to: scaled(quad.topRight))
            path.addLine(to: scaled(quad.bottomRight))
            path.addLine(to: scaled(quad.bottomLeft))
            path.closeSubpath()
        }
        .stroke(Color.accentColor, lineWidth: 2)
        .allowsHitTesting(false)
    }

    private func scaled(_ point: CGPoint) -> CGPoint {
        CGPoint(x: point.x * size.width, y: point.y * size.height)
    }
}
