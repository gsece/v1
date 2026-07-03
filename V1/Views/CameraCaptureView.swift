import SwiftUI
import AVFoundation

/// Custom AVFoundation camera with an alignment guide overlay (DESIGN 4.1,
/// 4.3 screen 2). Calls `onFinish` with nil when the user cancels.
struct CameraCaptureView: View {
    var onFinish: (UIImage?) -> Void

    @StateObject private var camera = CameraController()

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            if camera.isDenied {
                VStack(spacing: 16) {
                    Image(systemName: "camera.fill")
                        .font(.largeTitle)
                        .foregroundStyle(.secondary)
                    Text("Camera access is needed to photograph your wall.\nEnable it in Settings, or import a photo from your library instead.")
                        .multilineTextAlignment(.center)
                        .foregroundStyle(.white)
                    Button("Cancel") { onFinish(nil) }
                        .buttonStyle(.borderedProminent)
                }
                .padding()
            } else {
                CameraPreview(session: camera.session)
                    .ignoresSafeArea()
                guideOverlay
                VStack {
                    HStack {
                        Button("Cancel") { onFinish(nil) }
                            .tint(.white)
                            .padding()
                        Spacer()
                    }
                    Spacer()
                    Text("Fit the whole wall inside the frame.\nShoot square-on to the wall plane, with even lighting.")
                        .font(.footnote)
                        .multilineTextAlignment(.center)
                        .foregroundStyle(.white)
                        .padding(8)
                        .background(RoundedRectangle(cornerRadius: 8).fill(.black.opacity(0.5)))
                    captureButton
                        .padding(.bottom, 30)
                }
            }
        }
        .onAppear { camera.start() }
        .onDisappear { camera.stop() }
    }

    private var guideOverlay: some View {
        RoundedRectangle(cornerRadius: 12)
            .stroke(Color.white.opacity(0.7), style: StrokeStyle(lineWidth: 2, dash: [10, 8]))
            .padding(24)
            .allowsHitTesting(false)
    }

    private var captureButton: some View {
        Button {
            camera.capture { image in
                onFinish(image)
            }
        } label: {
            ZStack {
                Circle().stroke(Color.white, lineWidth: 4).frame(width: 74, height: 74)
                Circle().fill(Color.white).frame(width: 60, height: 60)
            }
        }
        .accessibilityLabel("Take photo")
    }
}

final class CameraController: NSObject, ObservableObject {
    let session = AVCaptureSession()
    @Published var isDenied = false

    private let photoOutput = AVCapturePhotoOutput()
    private let sessionQueue = DispatchQueue(label: "v1.camera.session")
    private var isConfigured = false
    private var completion: ((UIImage?) -> Void)?

    func start() {
        AVCaptureDevice.requestAccess(for: .video) { [weak self] granted in
            guard let self else { return }
            DispatchQueue.main.async { self.isDenied = !granted }
            guard granted else { return }
            self.sessionQueue.async {
                self.configureIfNeeded()
                if !self.session.isRunning {
                    self.session.startRunning()
                }
            }
        }
    }

    func stop() {
        sessionQueue.async {
            if self.session.isRunning {
                self.session.stopRunning()
            }
        }
    }

    func capture(_ completion: @escaping (UIImage?) -> Void) {
        self.completion = completion
        sessionQueue.async {
            guard self.session.isRunning else {
                DispatchQueue.main.async { completion(nil) }
                return
            }
            let settings = AVCapturePhotoSettings()
            settings.maxPhotoDimensions = self.photoOutput.maxPhotoDimensions
            self.photoOutput.capturePhoto(with: settings, delegate: self)
        }
    }

    private func configureIfNeeded() {
        guard !isConfigured else { return }
        session.beginConfiguration()
        session.sessionPreset = .photo
        let device = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .back)
        if let device, let input = try? AVCaptureDeviceInput(device: device), session.canAddInput(input) {
            session.addInput(input)
        }
        if session.canAddOutput(photoOutput) {
            session.addOutput(photoOutput)
        }
        // Cap capture resolution to whichever supported option is closest to
        // the long edge the pipeline downsizes to anyway (ImageStore.
        // workingMaxDimension, ~12MP) — capturing at sensor-native
        // resolution (up to 48MP on recent iPhones) only spikes memory for
        // no benefit. Closest-match (not "smallest available") so we land on
        // the device's standard ~12MP mode rather than under- or over-shooting.
        let target = ImageStore.workingMaxDimension
        if let dimensions = device?.activeFormat.supportedMaxPhotoDimensions
            .min(by: { abs(CGFloat($0.width) - target) < abs(CGFloat($1.width) - target) }) {
            photoOutput.maxPhotoDimensions = dimensions
        }
        session.commitConfiguration()
        isConfigured = true
    }
}

extension CameraController: AVCapturePhotoCaptureDelegate {
    func photoOutput(_ output: AVCapturePhotoOutput, didFinishProcessingPhoto photo: AVCapturePhoto, error: Error?) {
        let image = photo.fileDataRepresentation().flatMap { UIImage(data: $0) }
        DispatchQueue.main.async {
            self.completion?(image)
            self.completion = nil
        }
    }
}

struct CameraPreview: UIViewRepresentable {
    let session: AVCaptureSession

    final class PreviewView: UIView {
        override class var layerClass: AnyClass { AVCaptureVideoPreviewLayer.self }
        var previewLayer: AVCaptureVideoPreviewLayer { layer as! AVCaptureVideoPreviewLayer }
    }

    func makeUIView(context: Context) -> PreviewView {
        let view = PreviewView()
        view.previewLayer.session = session
        view.previewLayer.videoGravity = .resizeAspectFill
        return view
    }

    func updateUIView(_ uiView: PreviewView, context: Context) {}
}
