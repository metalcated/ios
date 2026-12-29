@preconcurrency import AVFoundation
import SwiftUI

/// What the back camera sees, and the text of each QR code in it. Nothing is recorded or
/// kept. It needs the camera's permission (`CameraAccess`).
struct CodeCamera: UIViewRepresentable {
    let saw: (String) -> Void

    func makeCoordinator() -> CodeReader { CodeReader(saw: saw) }

    func makeUIView(context: Context) -> CameraPicture {
        let view = CameraPicture()
        context.coordinator.start(on: view.picture)
        return view
    }

    func updateUIView(_ view: CameraPicture, context: Context) {}

    static func dismantleUIView(_ view: CameraPicture, coordinator: CodeReader) {
        coordinator.stop()
    }
}

/// Whether the camera can be used.
enum CameraAccess {
    case notAsked, allowed, denied
    /// There is none (the simulator).
    case none

    static var now: CameraAccess {
        guard AVCaptureDevice.default(for: .video) != nil else { return .none }
        return switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized: .allowed
        case .notDetermined: .notAsked
        default: .denied
        }
    }

    /// iOS's own question, the first time.
    static func ask() async -> CameraAccess {
        guard now == .notAsked else { return now }
        return await AVCaptureDevice.requestAccess(for: .video) ? .allowed : .denied
    }
}

/// The view of the camera's picture, filling it.
final class CameraPicture: UIView {
    override class var layerClass: AnyClass { AVCaptureVideoPreviewLayer.self }

    var picture: AVCaptureVideoPreviewLayer { layer as! AVCaptureVideoPreviewLayer }
}

/// Runs the camera and reads its codes.
final class CodeReader: NSObject {
    private let saw: (String) -> Void
    private let session = AVCaptureSession()
    /// Starting and stopping the camera blocks for a moment: never on the main thread.
    private let queue = DispatchQueue(label: "dev.metalcated.mirador.camera")
    /// Keeps the picture upright as an iPad turns.
    private var upright: AVCaptureDevice.RotationCoordinator?
    private var turns: NSKeyValueObservation?
    private weak var picture: AVCaptureVideoPreviewLayer?

    init(saw: @escaping (String) -> Void) {
        self.saw = saw
    }

    func start(on picture: AVCaptureVideoPreviewLayer) {
        guard let camera = AVCaptureDevice.default(for: .video),
              let input = try? AVCaptureDeviceInput(device: camera), session.canAddInput(input) else { return }
        session.addInput(input)
        let codes = AVCaptureMetadataOutput()
        guard session.canAddOutput(codes) else { return }
        session.addOutput(codes)
        codes.setMetadataObjectsDelegate(self, queue: .main)
        if codes.availableMetadataObjectTypes.contains(.qr) { codes.metadataObjectTypes = [.qr] }
        picture.session = session
        picture.videoGravity = .resizeAspectFill
        let upright = AVCaptureDevice.RotationCoordinator(device: camera, previewLayer: picture)
        self.upright = upright
        self.picture = picture
        turns = upright.observe(\.videoRotationAngleForHorizonLevelPreview, options: [.initial, .new]) { [weak self] _, change in
            guard let angle = change.newValue else { return }
            Task { @MainActor [weak self] in self?.turn(to: angle) }
        }
        queue.async { [session] in session.startRunning() }
    }

    private func turn(to angle: CGFloat) {
        guard let connection = picture?.connection, connection.isVideoRotationAngleSupported(angle) else { return }
        connection.videoRotationAngle = angle
    }

    func stop() {
        turns = nil
        queue.async { [session] in session.stopRunning() }
    }
}

extension CodeReader: AVCaptureMetadataOutputObjectsDelegate {
    nonisolated func metadataOutput(
        _ output: AVCaptureMetadataOutput, didOutput objects: [AVMetadataObject], from connection: AVCaptureConnection
    ) {
        let texts = objects.compactMap { ($0 as? AVMetadataMachineReadableCodeObject)?.stringValue }
        // Called on the main queue (`setMetadataObjectsDelegate`).
        MainActor.assumeIsolated { texts.forEach(saw) }
    }
}
