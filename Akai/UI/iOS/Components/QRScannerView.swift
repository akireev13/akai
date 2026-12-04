#if os(iOS)
import SwiftUI
import UIKit
import AVFoundation

struct QRScannerView: View {
    var onCode: (String) -> Void

    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @State private var status = AVCaptureDevice.authorizationStatus(for: .video)
    @State private var cameraUnavailable = false
    @State private var didScan = false

    var body: some View {
        ZStack {
            Color.black
                .ignoresSafeArea()

            content
        }
        .overlay(alignment: .topTrailing) {
            Button(action: { dismiss() }) {
                Image(systemName: "xmark")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(Color.white)
                    .frame(width: 36, height: 36)
                    .background(Color.black.opacity(0.45), in: Circle())
            }
            .buttonStyle(GrowingButton())
            .padding(16)
            .accessibilityLabel(Text("Close"))
        }
        .task {
            guard status == .notDetermined else { return }
            let granted = await AVCaptureDevice.requestAccess(for: .video)
            status = granted ? .authorized : .denied
        }
    }

    @ViewBuilder
    private var content: some View {
        if cameraUnavailable {
            message(
                systemImage: "camera",
                title: Text("Camera is not available"),
                detail: Text("This device has no camera that can scan a QR code."),
                showsSettings: false
            )
        } else {
            switch status {
            case .authorized:
                ZStack {
                    QRCameraPreview(
                        onCode: { code in handle(code) },
                        onUnavailable: { cameraUnavailable = true }
                    )
                    .ignoresSafeArea()

                    RoundedRectangle(cornerRadius: 24, style: .continuous)
                        .stroke(Color.white.opacity(0.85), lineWidth: 3)
                        .frame(width: 240, height: 240)
                        .accessibilityHidden(true)

                    VStack {
                        Spacer()

                        Text("Point the camera at the QR code on your other device")
                            .font(.system(size: 15))
                            .foregroundStyle(Color.white)
                            .multilineTextAlignment(.center)
                            .padding(.horizontal, 16)
                            .padding(.vertical, 10)
                            .background(Color.black.opacity(0.55), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                            .padding(.horizontal, 24)
                            .padding(.bottom, 32)
                    }
                }
            case .notDetermined:
                ProgressView()
                    .tint(Color.white)
            default:
                message(
                    systemImage: "camera.fill",
                    title: Text("Camera access is off"),
                    detail: Text("Allow Akai to use the camera in Settings to scan the QR code."),
                    showsSettings: true
                )
            }
        }
    }

    private func message(systemImage: String, title: Text, detail: Text, showsSettings: Bool) -> some View {
        VStack(spacing: 14) {
            Image(systemName: systemImage)
                .font(.system(size: 36, weight: .light))
                .foregroundStyle(Color(.systemGray))
                .accessibilityHidden(true)

            title
                .font(.system(size: 16, weight: .medium))
                .foregroundStyle(Color.white)
                .multilineTextAlignment(.center)

            detail
                .font(.system(size: 14))
                .foregroundStyle(Color(.systemGray))
                .multilineTextAlignment(.center)

            if showsSettings {
                Button(action: { openSettings() }) {
                    Label("Open Settings", systemImage: "gearshape")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(Color.white)
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 9)
                .background(Color.accentColor, in: Capsule())
                .buttonStyle(GrowingButton())
                .padding(.top, 6)
            }
        }
        .frame(maxWidth: 360)
        .padding(24)
    }

    private func handle(_ code: String) {
        guard !didScan else { return }
        didScan = true
        UINotificationFeedbackGenerator().notificationOccurred(.success)
        onCode(code)
    }

    private func openSettings() {
        guard let url = URL(string: UIApplication.openSettingsURLString) else { return }
        openURL(url)
    }
}

private struct QRCameraPreview: UIViewControllerRepresentable {
    var onCode: (String) -> Void
    var onUnavailable: () -> Void

    func makeUIViewController(context: Context) -> QRCaptureViewController {
        let controller = QRCaptureViewController()
        controller.onCode = onCode
        controller.onUnavailable = onUnavailable
        return controller
    }

    func updateUIViewController(_ controller: QRCaptureViewController, context: Context) {
        controller.onCode = onCode
        controller.onUnavailable = onUnavailable
    }

    static func dismantleUIViewController(_ controller: QRCaptureViewController, coordinator: ()) {
        controller.stopRunning()
    }
}

private final class QRCaptureViewController: UIViewController {
    var onCode: ((String) -> Void)?
    var onUnavailable: (() -> Void)?

    private let session = AVCaptureSession()
    private let sessionQueue = DispatchQueue(label: "akai.qr-scanner.session")
    private let previewLayer = AVCaptureVideoPreviewLayer()
    private let receiver = QRMetadataReceiver()
    private var isConfigured = false
    private var hasDelivered = false

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .black
        previewLayer.session = session
        previewLayer.videoGravity = .resizeAspectFill
        view.layer.addSublayer(previewLayer)
        receiver.controller = self
        configure()
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        previewLayer.frame = view.bounds
        CATransaction.commit()
        updatePreviewRotation()
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        startRunning()
    }

    override func viewDidDisappear(_ animated: Bool) {
        super.viewDidDisappear(animated)
        stopRunning()
    }

    func deliver(_ code: String) {
        guard !hasDelivered else { return }
        hasDelivered = true
        stopRunning()
        onCode?(code)
    }

    func startRunning() {
        guard isConfigured, !hasDelivered else { return }
        let session = self.session
        sessionQueue.async {
            if !session.isRunning {
                session.startRunning()
            }
        }
    }

    func stopRunning() {
        let session = self.session
        sessionQueue.async {
            if session.isRunning {
                session.stopRunning()
            }
        }
    }

    private func configure() {
        guard let device = AVCaptureDevice.default(for: .video),
              let input = try? AVCaptureDeviceInput(device: device) else {
            reportUnavailable()
            return
        }
        let output = AVCaptureMetadataOutput()
        session.beginConfiguration()
        guard session.canAddInput(input), session.canAddOutput(output) else {
            session.commitConfiguration()
            reportUnavailable()
            return
        }
        session.addInput(input)
        session.addOutput(output)
        guard output.availableMetadataObjectTypes.contains(.qr) else {
            session.commitConfiguration()
            reportUnavailable()
            return
        }
        output.setMetadataObjectsDelegate(receiver, queue: .main)
        output.metadataObjectTypes = [.qr]
        session.commitConfiguration()
        isConfigured = true
    }

    private func reportUnavailable() {
        Task { @MainActor [weak self] in
            self?.onUnavailable?()
        }
    }

    private func updatePreviewRotation() {
        guard let connection = previewLayer.connection else { return }
        let angle: CGFloat
        switch view.window?.windowScene?.interfaceOrientation {
        case .landscapeLeft:
            angle = 180
        case .landscapeRight:
            angle = 0
        case .portraitUpsideDown:
            angle = 270
        default:
            angle = 90
        }
        if connection.isVideoRotationAngleSupported(angle), connection.videoRotationAngle != angle {
            connection.videoRotationAngle = angle
        }
    }
}

private final class QRMetadataReceiver: NSObject, AVCaptureMetadataOutputObjectsDelegate {
    weak var controller: QRCaptureViewController?

    func metadataOutput(_ output: AVCaptureMetadataOutput, didOutput metadataObjects: [AVMetadataObject], from connection: AVCaptureConnection) {
        let object = metadataObjects
            .compactMap { $0 as? AVMetadataMachineReadableCodeObject }
            .first { $0.type == .qr }
        guard let code = object?.stringValue, !code.isEmpty else { return }
        MainActor.assumeIsolated {
            guard let controller else { return }
            controller.deliver(code)
        }
    }
}

#Preview {
    QRScannerView(onCode: { _ in })
}
#endif
