import SwiftUI
import PhotosUI

/// The full scan flow (DESIGN 3.4): photo input → perspective correction with
/// manual corner fallback → hold detection → manual correction → save.
/// With `rescanOf` set, saving archives the old wall version and creates the
/// next version instead (DESIGN 2.1 Re-scan).
struct AddWallFlowView: View {
    var rescanOf: Wall? = nil

    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext

    private enum Step {
        case source
        case corners
        case review
        case details
    }

    @State private var step: Step = .source
    @State private var originalPhoto: UIImage?
    @State private var quad: Quad = .defaultInset
    @State private var autoQuadFailed = false
    @State private var correctedImage: UIImage?
    @State private var holds: [DetectedHold] = []
    @State private var detectorName = ""
    @State private var isWorking = false
    @State private var workingMessage = ""
    @State private var errorMessage: String?
    @State private var showCamera = false
    @State private var pickedItem: PhotosPickerItem?
    @State private var name = ""
    @State private var location = ""

    var body: some View {
        NavigationStack {
            Group {
                switch step {
                case .source:
                    sourceStep
                case .corners:
                    if let originalPhoto {
                        CornerAdjustView(
                            image: originalPhoto,
                            quad: $quad,
                            autoDetectFailed: autoQuadFailed,
                            onContinue: flattenAndDetect
                        )
                    }
                case .review:
                    if let correctedImage {
                        ScanReviewView(
                            image: correctedImage,
                            holds: $holds,
                            detectorName: detectorName,
                            onBack: { step = .corners },
                            onContinue: { step = .details }
                        )
                    }
                case .details:
                    detailsStep
                }
            }
            .overlay {
                if isWorking {
                    VStack(spacing: 12) {
                        ProgressView()
                        Text(workingMessage).font(.footnote)
                    }
                    .padding(24)
                    .background(RoundedRectangle(cornerRadius: 12).fill(.ultraThinMaterial))
                }
            }
            .navigationTitle(rescanOf == nil ? "New Wall" : "Re-scan Wall")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
            }
            .fullScreenCover(isPresented: $showCamera) {
                CameraCaptureView { image in
                    showCamera = false
                    if let image {
                        photoSelected(image)
                    }
                }
            }
            .onChange(of: pickedItem) { _, _ in
                loadPickedPhoto()
            }
            .alert("Something went wrong", isPresented: Binding(
                get: { errorMessage != nil },
                set: { if !$0 { errorMessage = nil } }
            )) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(errorMessage ?? "")
            }
            .onAppear {
                if let rescanOf {
                    name = rescanOf.name
                    location = rescanOf.location ?? ""
                }
            }
        }
        .interactiveDismissDisabled(step != .source)
    }

    // MARK: - Step 1: photo source + guidance (DESIGN 2.1 Photo guidance)

    private var sourceStep: some View {
        ScrollView {
            VStack(spacing: 16) {
                GroupBox {
                    VStack(alignment: .leading, spacing: 10) {
                        Label("Fit the whole wall in the frame", systemImage: "rectangle.dashed")
                        Label("Shoot square-on — as perpendicular to the wall plane as you can, even on overhangs", systemImage: "camera.viewfinder")
                        Label("Use even lighting; avoid glare and harsh shadows", systemImage: "sun.max")
                        Label("Clear people, pads, and gear off the wall first", systemImage: "figure.climbing")
                    }
                    .font(.subheadline)
                    .frame(maxWidth: .infinity, alignment: .leading)
                } label: {
                    Text("Photo tips")
                }

                if let rescanOf {
                    GroupBox {
                        Text("Re-scanning creates version \(rescanOf.version + 1) of this wall. Version \(rescanOf.version) and its \(rescanOf.routes.count) routes will be archived — kept read-only, never deleted.")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    } label: {
                        Label("About re-scanning", systemImage: "clock.arrow.circlepath")
                    }
                }

                if UIImagePickerController.isSourceTypeAvailable(.camera) {
                    Button {
                        showCamera = true
                    } label: {
                        Label("Take Photo", systemImage: "camera")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)
                }

                PhotosPicker(selection: $pickedItem, matching: .images) {
                    Label("Choose from Library", systemImage: "photo.on.rectangle")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
                .controlSize(.large)
            }
            .padding()
        }
    }

    private func loadPickedPhoto() {
        guard let item = pickedItem else { return }
        Task {
            let data = try? await item.loadTransferable(type: Data.self)
            await MainActor.run {
                pickedItem = nil
                if let data, let image = UIImage(data: data) {
                    photoSelected(image)
                } else {
                    errorMessage = "Could not load that photo."
                }
            }
        }
    }

    private func photoSelected(_ image: UIImage) {
        let prepared = image.scaledDown(maxDimension: ImageStore.workingMaxDimension)
        originalPhoto = prepared
        isWorking = true
        workingMessage = "Detecting wall corners…"
        Task {
            let detected = await PerspectiveCorrector.detectWallQuad(in: prepared)
            await MainActor.run {
                quad = detected ?? .defaultInset
                autoQuadFailed = detected == nil
                isWorking = false
                step = .corners
            }
        }
    }

    // MARK: - Steps 2–3: flatten + detect

    private func flattenAndDetect() {
        guard let originalPhoto else { return }
        let currentQuad = quad
        isWorking = true
        workingMessage = "Flattening photo and detecting holds…"
        Task {
            let flattened = await Task.detached(priority: .userInitiated) {
                PerspectiveCorrector.flatten(originalPhoto, quad: currentQuad)
            }.value
            guard let flattened else {
                await MainActor.run {
                    isWorking = false
                    errorMessage = "Could not flatten the photo. Try adjusting the corners."
                }
                return
            }
            do {
                let result = try await ScanPipeline.detectHolds(in: flattened)
                await MainActor.run {
                    correctedImage = flattened
                    holds = result.holds
                    detectorName = result.detectorName
                    isWorking = false
                    step = .review
                }
            } catch {
                await MainActor.run {
                    isWorking = false
                    errorMessage = "Hold detection failed: \(error.localizedDescription)"
                }
            }
        }
    }

    // MARK: - Step 4: details + save

    private var detailsStep: some View {
        Form {
            Section("Wall") {
                TextField("Name", text: $name)
                TextField("Location (optional)", text: $location)
            }
            Section {
                LabeledContent("Holds", value: "\(holds.count)")
                if let rescanOf {
                    LabeledContent("New version", value: "v\(rescanOf.version + 1)")
                }
            }
            Section {
                Button(rescanOf == nil ? "Save Wall" : "Save New Version") {
                    save()
                }
                .disabled(name.trimmed.isEmpty || correctedImage == nil)
            }
        }
    }

    private func save() {
        guard let correctedImage else { return }
        do {
            let service = WallService(context: modelContext)
            let trimmedLocation = location.trimmed.isEmpty ? nil : location.trimmed
            if let rescanOf {
                try service.rescan(
                    of: rescanOf,
                    name: name.trimmed,
                    location: trimmedLocation,
                    image: correctedImage,
                    holds: holds
                )
            } else {
                try service.createWall(
                    name: name.trimmed,
                    location: trimmedLocation,
                    image: correctedImage,
                    holds: holds
                )
            }
            dismiss()
        } catch {
            errorMessage = "Could not save the wall: \(error.localizedDescription)"
        }
    }
}
