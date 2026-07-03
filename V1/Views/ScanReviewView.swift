import SwiftUI

/// Required manual-correction UI (DESIGN 2.1, 3.4 stage 5): review detected
/// holds on the corrected image, add missed holds, remove false positives,
/// and move/resize boxes.
struct ScanReviewView: View {
    let image: UIImage
    @Binding var holds: [DetectedHold]
    let detectorName: String
    var onBack: () -> Void
    var onContinue: () -> Void

    private enum Mode: String, CaseIterable {
        case select = "Select"
        case add = "Add Hold"
    }

    @State private var mode: Mode = .select
    @State private var selectedId: UUID?
    @State private var confirmBack = false

    var body: some View {
        VStack(spacing: 8) {
            Text("\(holds.count) holds · detected via \(detectorName)")
                .font(.footnote)
                .foregroundStyle(.secondary)

            Picker("Mode", selection: $mode) {
                ForEach(Mode.allCases, id: \.self) { Text($0.rawValue) }
            }
            .pickerStyle(.segmented)
            .padding(.horizontal)

            Text(mode == .select
                 ? "Tap a box to select it; drag a selected box to move it."
                 : "Tap anywhere a hold was missed to add it.")
                .font(.caption2)
                .foregroundStyle(.secondary)

            ZoomableView(doubleTapToReset: false) {
                WallCanvas(image: image, onTap: handleTap) { size in
                    DetectedHoldsOverlay(
                        holds: holds,
                        selectedId: selectedId,
                        canvasSize: size,
                        onDragChanged: moveHold,
                        onDragEnded: refreshHold
                    )
                }
            }
            .clipped()

            if let index = selectedIndex {
                selectedControls(index)
            }

            HStack {
                Button("Adjust Corners") { confirmBack = true }
                Spacer()
                Button("Continue") {
                    holds = ScanPipeline.refreshFeatures(for: holds, image: image)
                    onContinue()
                }
                .buttonStyle(.borderedProminent)
            }
            .padding()
        }
        .confirmationDialog(
            "Going back re-runs hold detection and discards your hold edits.",
            isPresented: $confirmBack,
            titleVisibility: .visible
        ) {
            Button("Adjust Corners", role: .destructive, action: onBack)
        }
    }

    private var selectedIndex: Int? {
        guard let selectedId else { return nil }
        return holds.firstIndex { $0.id == selectedId }
    }

    // MARK: - Editing

    private func handleTap(_ point: CGPoint) {
        switch mode {
        case .select:
            selectedId = nearestDetectedHold(at: point)?.id
        case .add:
            addHold(at: point)
        }
    }

    private func nearestDetectedHold(at point: CGPoint) -> DetectedHold? {
        var best: (hold: DetectedHold, distance: CGFloat)?
        for hold in holds {
            let center = CGPoint(x: hold.box.midX, y: hold.box.midY)
            let distance = hypot(point.x - center.x, point.y - center.y)
            let threshold = max(0.035, hypot(hold.box.width, hold.box.height) * 0.75)
            if distance <= threshold, distance < (best?.distance ?? .infinity) {
                best = (hold, distance)
            }
        }
        return best?.hold
    }

    private func addHold(at point: CGPoint) {
        // Square in pixel terms: normalized height compensates for aspect.
        let aspect = image.size.width / max(image.size.height, 1)
        let width: CGFloat = 0.045
        let height = width * aspect
        let box = clampedToUnit(CGRect(
            x: point.x - width / 2,
            y: point.y - height / 2,
            width: width,
            height: height
        ))
        var hold = DetectedHold(box: box)
        if let cgImage = image.cgImage {
            hold.color = ColorAnalysis.dominantColor(in: cgImage, box: box)
        }
        hold.size = ScanPipeline.sizeCategory(for: box)
        holds.append(hold)
        selectedId = hold.id
    }

    private func moveHold(_ id: UUID, to normalizedCenter: CGPoint) {
        guard let index = holds.firstIndex(where: { $0.id == id }) else { return }
        var box = holds[index].box
        box.origin = CGPoint(
            x: normalizedCenter.x - box.width / 2,
            y: normalizedCenter.y - box.height / 2
        )
        holds[index].box = clampedToUnit(box)
    }

    private func refreshHold(_ id: UUID) {
        guard let index = holds.firstIndex(where: { $0.id == id }),
              let cgImage = image.cgImage else { return }
        holds[index].color = ColorAnalysis.dominantColor(in: cgImage, box: holds[index].box)
        holds[index].size = ScanPipeline.sizeCategory(for: holds[index].box)
    }

    private func clampedToUnit(_ rect: CGRect) -> CGRect {
        var box = rect
        box.size.width = min(box.width, 1)
        box.size.height = min(box.height, 1)
        box.origin.x = min(max(box.origin.x, 0), 1 - box.width)
        box.origin.y = min(max(box.origin.y, 0), 1 - box.height)
        return box
    }

    // MARK: - Selected hold controls

    private func selectedControls(_ index: Int) -> some View {
        let hold = holds[index]
        return HStack(spacing: 12) {
            Circle()
                .fill(hold.color.color)
                .frame(width: 22, height: 22)
                .overlay(Circle().stroke(.secondary, lineWidth: 1))
            Text("\(hold.color.name) · \(hold.size.rawValue)")
                .font(.caption)
            Slider(value: sizeBinding(for: index), in: 0.015...0.15)
            Button(role: .destructive) {
                holds.remove(at: index)
                selectedId = nil
            } label: {
                Image(systemName: "trash")
            }
        }
        .padding(.horizontal)
    }

    private func sizeBinding(for index: Int) -> Binding<Double> {
        Binding(
            get: { holds.indices.contains(index) ? holds[index].box.width : 0.045 },
            set: { newWidth in
                guard holds.indices.contains(index) else { return }
                var box = holds[index].box
                let ratio = box.width > 0 ? box.height / box.width : 1
                let center = CGPoint(x: box.midX, y: box.midY)
                box.size = CGSize(width: newWidth, height: newWidth * ratio)
                box.origin = CGPoint(x: center.x - box.width / 2, y: center.y - box.height / 2)
                holds[index].box = clampedToUnit(box)
            }
        )
    }
}

/// Detection boxes over the corrected photo; the selected box is draggable.
private struct DetectedHoldsOverlay: View {
    let holds: [DetectedHold]
    let selectedId: UUID?
    let canvasSize: CGSize
    var onDragChanged: (UUID, CGPoint) -> Void
    var onDragEnded: (UUID) -> Void

    var body: some View {
        ZStack(alignment: .topLeading) {
            ForEach(holds) { hold in
                let rect = hold.box.scaled(to: canvasSize)
                let isSelected = hold.id == selectedId
                if isSelected {
                    marker(rect, selected: true)
                        .gesture(dragGesture(for: hold.id))
                } else {
                    marker(rect, selected: false)
                }
            }
        }
    }

    private func marker(_ rect: CGRect, selected: Bool) -> some View {
        Ellipse()
            .stroke(
                selected ? Color.orange : Color.cyan.opacity(0.8),
                lineWidth: selected ? 3 : 1.5
            )
            .frame(width: max(rect.width, 8) + 4, height: max(rect.height, 8) + 4)
            .contentShape(Ellipse())
            .position(x: rect.midX, y: rect.midY)
    }

    private func dragGesture(for id: UUID) -> some Gesture {
        DragGesture(coordinateSpace: .named(WallCanvas<EmptyView>.coordinateSpaceName))
            .onChanged { value in
                guard canvasSize.width > 0, canvasSize.height > 0 else { return }
                onDragChanged(id, CGPoint(
                    x: value.location.x / canvasSize.width,
                    y: value.location.y / canvasSize.height
                ))
            }
            .onEnded { _ in onDragEnded(id) }
    }
}
