#if canImport(UIKit) && !os(watchOS)
import AVFoundation
import SwiftUI
import UIKit

/// A live camera preview that reports every QR code it reads, on the main
/// actor. The back camera by default — staff scanning a ticket at the door;
/// the kiosk passes `.front`, facing the person checking in.
///
/// It starts the camera when it appears and stops it when it leaves, so a
/// screen shows it only once the camera is wanted.
public struct QRCameraView: UIViewRepresentable {
    private let position: AVCaptureDevice.Position
    private let onCode: @MainActor (String) -> Void

    public init(
        position: AVCaptureDevice.Position = .back,
        onCode: @escaping @MainActor (String) -> Void
    ) {
        self.position = position
        self.onCode = onCode
    }

    public func makeUIView(context: Context) -> PreviewView {
        let view = PreviewView(position: position)
        view.capture.onCode = onCode
        view.capture.start(position: position)
        return view
    }

    public func updateUIView(_ view: PreviewView, context: Context) {
        view.capture.onCode = onCode
    }

    public static func dismantleUIView(_ view: PreviewView, coordinator: ()) {
        view.capture.stop()
    }

    public final class PreviewView: UIView {
        let capture = QRCapture()
        private let position: AVCaptureDevice.Position

        override public class var layerClass: AnyClass { AVCaptureVideoPreviewLayer.self }

        init(position: AVCaptureDevice.Position) {
            self.position = position
            super.init(frame: .zero)
            backgroundColor = .black
            if let preview = layer as? AVCaptureVideoPreviewLayer {
                preview.session = capture.session
                preview.videoGravity = .resizeAspectFill
            }
        }

        required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

        override public func layoutSubviews() {
            super.layoutSubviews()
            // A front camera on a stand turns with the iPad; keep its preview
            // upright. The back camera keeps the system's own orientation.
            guard position == .front,
                  let connection = (layer as? AVCaptureVideoPreviewLayer)?.connection,
                  let scene = window?.windowScene else { return }
            let angle: CGFloat = switch scene.effectiveGeometry.interfaceOrientation {
            case .landscapeLeft: 180
            case .landscapeRight: 0
            case .portraitUpsideDown: 270
            default: 90
            }
            if connection.isVideoRotationAngleSupported(angle) {
                connection.videoRotationAngle = angle
            }
        }
    }
}

/// The capture session and its QR metadata output. Configured and run on its
/// own queue (AVFoundation's start/stop block); codes arrive on the main queue.
final class QRCapture: NSObject, AVCaptureMetadataOutputObjectsDelegate, @unchecked Sendable {
    let session = AVCaptureSession()
    /// Read and written on the main queue only.
    var onCode: (@MainActor (String) -> Void)?
    private let queue = DispatchQueue(label: "website.sessions.qr-camera")
    private var configured = false

    func start(position: AVCaptureDevice.Position) {
        queue.async { [self] in
            if !configured {
                configured = true
                session.beginConfiguration()
                let device = position == .back
                    ? AVCaptureDevice.default(for: .video)
                    : AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: position)
                        ?? AVCaptureDevice.default(for: .video)
                if let device,
                   let input = try? AVCaptureDeviceInput(device: device),
                   session.canAddInput(input) {
                    session.addInput(input)
                }
                let output = AVCaptureMetadataOutput()
                if session.canAddOutput(output) {
                    session.addOutput(output)
                    output.setMetadataObjectsDelegate(self, queue: .main)
                    if output.availableMetadataObjectTypes.contains(.qr) {
                        output.metadataObjectTypes = [.qr]
                    }
                }
                session.commitConfiguration()
            }
            if !session.isRunning { session.startRunning() }
        }
    }

    func stop() {
        queue.async { [self] in
            if session.isRunning { session.stopRunning() }
        }
    }

    func metadataOutput(
        _ output: AVCaptureMetadataOutput,
        didOutput metadataObjects: [AVMetadataObject],
        from connection: AVCaptureConnection
    ) {
        guard let code = metadataObjects
            .compactMap({ ($0 as? AVMetadataMachineReadableCodeObject)?.stringValue })
            .first else { return }
        MainActor.assumeIsolated {
            onCode?(code)
        }
    }
}
#endif
