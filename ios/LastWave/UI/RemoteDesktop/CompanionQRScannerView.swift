import AVFoundation
import SwiftUI
import UIKit

/// Full-screen QR scanner for the LastWave Desktop pairing code (`LW1|ip:port|pin|ticket`).
struct CompanionQRScannerView: UIViewControllerRepresentable {
    let onCode: @MainActor (String) -> Void
    let onFailure: @MainActor (String) -> Void

    func makeUIViewController(context: Context) -> CompanionQRScannerController {
        let controller = CompanionQRScannerController()
        controller.onCode = onCode
        controller.onFailure = onFailure
        return controller
    }

    func updateUIViewController(_ uiViewController: CompanionQRScannerController, context: Context) {}
}

@MainActor
final class CompanionQRScannerController: UIViewController {
    var onCode: (@MainActor (String) -> Void)?
    var onFailure: (@MainActor (String) -> Void)?

    private var engine: CompanionQRScannerEngine?
    private var previewLayer: AVCaptureVideoPreviewLayer?
    private let hintLabel = UILabel()
    private var started = false

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .black

        hintLabel.text = "Point the camera at the QR code in LastWave Desktop → Settings → Desktop remote"
        hintLabel.textColor = .white
        hintLabel.font = .preferredFont(forTextStyle: .footnote)
        hintLabel.numberOfLines = 0
        hintLabel.textAlignment = .center
        hintLabel.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(hintLabel)

        NSLayoutConstraint.activate([
            hintLabel.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 24),
            hintLabel.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -24),
            hintLabel.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor, constant: -28)
        ])
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        guard !started else {
            engine?.start()
            return
        }
        started = true
        requestCameraAccess()
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        engine?.stop()
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        previewLayer?.frame = view.bounds
    }

    private func requestCameraAccess() {
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized:
            startEngine()
        case .notDetermined:
            AVCaptureDevice.requestAccess(for: .video) { [weak self] granted in
                Task { @MainActor in
                    guard let self else { return }
                    if granted {
                        self.startEngine()
                    } else {
                        self.onFailure?("Camera access is needed to scan the QR code. You can paste the pairing code below instead.")
                    }
                }
            }
        default:
            onFailure?("Camera access is turned off for LastWave. Enable it in Settings, or paste the pairing code below.")
        }
    }

    private func startEngine() {
        if let engine {
            engine.start()
            return
        }
        let engine = CompanionQRScannerEngine(
            onCode: { [weak self] code in
                Task { @MainActor in
                    guard let self else { return }
                    self.engine?.stop()
                    self.onCode?(code)
                }
            },
            onFailure: { [weak self] message in
                Task { @MainActor in
                    self?.onFailure?(message)
                }
            }
        )
        self.engine = engine
        let layer = engine.makePreviewLayer()
        layer.frame = view.bounds
        view.layer.insertSublayer(layer, at: 0)
        previewLayer = layer
        view.bringSubviewToFront(hintLabel)
        engine.start()
    }
}

/// Owns the `AVCaptureSession` and does all session work on a private serial queue (never the main thread).
private final class CompanionQRScannerEngine: NSObject, AVCaptureMetadataOutputObjectsDelegate, @unchecked Sendable {
    private let session = AVCaptureSession()
    private let sessionQueue = DispatchQueue(label: "com.lastwave.ios.desktop.qr")
    private let onCode: @Sendable (String) -> Void
    private let onFailure: @Sendable (String) -> Void
    private var configured = false
    private var delivered = false

    init(
        onCode: @escaping @Sendable (String) -> Void,
        onFailure: @escaping @Sendable (String) -> Void
    ) {
        self.onCode = onCode
        self.onFailure = onFailure
        super.init()
    }

    func makePreviewLayer() -> AVCaptureVideoPreviewLayer {
        let layer = AVCaptureVideoPreviewLayer(session: session)
        layer.videoGravity = .resizeAspectFill
        return layer
    }

    func start() {
        sessionQueue.async { [self] in
            if !configured {
                configure()
                configured = true
            }
            guard configured, !session.isRunning, !delivered else { return }
            session.startRunning()
        }
    }

    func stop() {
        sessionQueue.async { [self] in
            if session.isRunning {
                session.stopRunning()
            }
        }
    }

    private func configure() {
        guard let device = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .back),
              let input = try? AVCaptureDeviceInput(device: device),
              session.canAddInput(input) else {
            onFailure("No back camera is available on this device. Paste the pairing code below instead.")
            return
        }
        session.beginConfiguration()
        session.sessionPreset = .high
        session.addInput(input)

        let output = AVCaptureMetadataOutput()
        guard session.canAddOutput(output) else {
            session.commitConfiguration()
            onFailure("The camera couldn't be prepared for QR scanning. Paste the pairing code below instead.")
            return
        }
        session.addOutput(output)
        output.setMetadataObjectsDelegate(self, queue: sessionQueue)
        guard output.availableMetadataObjectTypes.contains(.qr) else {
            session.commitConfiguration()
            onFailure("QR scanning isn't available on this camera. Paste the pairing code below instead.")
            return
        }
        output.metadataObjectTypes = [.qr]
        session.commitConfiguration()
    }

    func metadataOutput(
        _ output: AVCaptureMetadataOutput,
        didOutput metadataObjects: [AVMetadataObject],
        from connection: AVCaptureConnection
    ) {
        guard !delivered else { return }
        let code = metadataObjects
            .compactMap { $0 as? AVMetadataMachineReadableCodeObject }
            .first { $0.type == .qr }?
            .stringValue
        guard let code, !code.isEmpty else { return }
        delivered = true
        onCode(code)
    }
}
