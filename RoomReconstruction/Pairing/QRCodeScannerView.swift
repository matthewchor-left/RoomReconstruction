//
//  QRCodeScannerView.swift
//  RoomReconstruction
//

import AVFoundation
import SwiftUI
import UIKit

enum QRCodeScannerAuthorization {

    static func errorMessage(for status: AVAuthorizationStatus) -> String? {
        switch status {
        case .authorized, .notDetermined:
            return nil
        case .denied, .restricted:
            return "Camera access is required to scan the viewer QR code. Enable it in Settings."
        @unknown default:
            return "Camera access is unavailable."
        }
    }
}

struct QRCodeScannerView: UIViewRepresentable {

    let isScanningEnabled: Bool
    let onCode: (String) -> Void
    let onError: (String) -> Void
    let onReady: () -> Void
    let onStopped: () -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(onCode: onCode, onError: onError, onReady: onReady, onStopped: onStopped)
    }

    func makeUIView(context: Context) -> ScannerPreviewView {
        let view = ScannerPreviewView()
        context.coordinator.attach(to: view)
        return view
    }

    func updateUIView(_ uiView: ScannerPreviewView, context: Context) {
        context.coordinator.setScanningEnabled(isScanningEnabled)
        context.coordinator.refreshAuthorization(previewView: uiView)
    }

    static func dismantleUIView(_ uiView: ScannerPreviewView, coordinator: Coordinator) {
        coordinator.detach(onComplete: coordinator.onStopped)
    }

    final class Coordinator: NSObject, AVCaptureMetadataOutputObjectsDelegate {

        private static let maxConfigureAttempts = 8
        private static let configureRetryDelay: TimeInterval = 0.15
        private static let cameraReleaseDelay: TimeInterval = 0.15

        private let session = AVCaptureSession()
        private let sessionQueue = DispatchQueue(label: "RoomReconstruction.QRCodeScanner.session")
        private var previewLayer: AVCaptureVideoPreviewLayer?
        private let onCode: (String) -> Void
        private let onError: (String) -> Void
        private let onReady: () -> Void
        let onStopped: () -> Void
        private var isScanningEnabled = true
        private var isProcessingCode = false
        private var isSessionConfigured = false
        private var isDetached = false

        init(
            onCode: @escaping (String) -> Void,
            onError: @escaping (String) -> Void,
            onReady: @escaping () -> Void,
            onStopped: @escaping () -> Void
        ) {
            self.onCode = onCode
            self.onError = onError
            self.onReady = onReady
            self.onStopped = onStopped
        }

        func attach(to view: ScannerPreviewView) {
            sessionQueue.async { [weak self] in
                self?.isDetached = false
            }
            refreshAuthorization(previewView: view)
        }

        func refreshAuthorization(previewView: ScannerPreviewView) {
            let authorization = AVCaptureDevice.authorizationStatus(for: .video)
            switch authorization {
            case .authorized:
                configureSessionIfNeeded(previewView: previewView)
            case .notDetermined:
                AVCaptureDevice.requestAccess(for: .video) { [weak self] granted in
                    DispatchQueue.main.async {
                        if granted {
                            self?.configureSessionIfNeeded(previewView: previewView)
                        } else {
                            self?.deliverError("Camera access is required to scan the viewer QR code. Enable it in Settings.")
                        }
                    }
                }
            case .denied, .restricted:
                deliverError(QRCodeScannerAuthorization.errorMessage(for: authorization) ?? "Camera access is unavailable.")
            @unknown default:
                deliverError(QRCodeScannerAuthorization.errorMessage(for: authorization) ?? "Camera access is unavailable.")
            }
        }

        func detach(onComplete: @escaping () -> Void) {
            sessionQueue.async { [weak self] in
                guard let self else {
                    DispatchQueue.main.async { onComplete() }
                    return
                }

                self.isDetached = true
                if self.session.isRunning {
                    self.session.stopRunning()
                }

                if self.isSessionConfigured {
                    self.session.beginConfiguration()
                    for input in self.session.inputs {
                        self.session.removeInput(input)
                    }
                    for output in self.session.outputs {
                        self.session.removeOutput(output)
                    }
                    self.session.commitConfiguration()
                    self.isSessionConfigured = false
                }

                DispatchQueue.main.async {
                    self.previewLayer?.removeFromSuperlayer()
                    self.previewLayer = nil

                    DispatchQueue.main.asyncAfter(deadline: .now() + Self.cameraReleaseDelay) {
                        onComplete()
                    }
                }
            }
        }

        func setScanningEnabled(_ enabled: Bool) {
            isScanningEnabled = enabled
            if enabled {
                isProcessingCode = false
            }
        }

        private func configureSessionIfNeeded(previewView: ScannerPreviewView, attempt: Int = 0) {
            sessionQueue.async { [weak self] in
                self?.configureSessionLocked(previewView: previewView, attempt: attempt)
            }
        }

        private func configureSessionLocked(previewView: ScannerPreviewView, attempt: Int) {
            guard !isDetached else { return }

            if isSessionConfigured {
                startSessionLocked(attempt: attempt)
                return
            }

            session.beginConfiguration()
            session.sessionPreset = .high

            guard let device = AVCaptureDevice.default(for: .video),
                  let input = try? AVCaptureDeviceInput(device: device),
                  session.canAddInput(input)
            else {
                session.commitConfiguration()
                retryConfigure(previewView: previewView, attempt: attempt)
                return
            }
            session.addInput(input)

            let output = AVCaptureMetadataOutput()
            guard session.canAddOutput(output) else {
                session.removeInput(input)
                session.commitConfiguration()
                retryConfigure(previewView: previewView, attempt: attempt)
                return
            }
            session.addOutput(output)
            output.setMetadataObjectsDelegate(self, queue: DispatchQueue.main)
            output.metadataObjectTypes = [.qr]
            session.commitConfiguration()
            isSessionConfigured = true

            DispatchQueue.main.async { [weak self] in
                guard let self else { return }

                let layer = AVCaptureVideoPreviewLayer(session: self.session)
                layer.videoGravity = .resizeAspectFill
                previewView.previewLayer = layer
                self.previewLayer = layer
                self.deliverReady()
            }

            startSessionLocked(attempt: attempt)
        }

        private func retryConfigure(previewView: ScannerPreviewView, attempt: Int) {
            guard attempt < Self.maxConfigureAttempts else {
                deliverError("Could not access the camera for QR scanning. Close and try again.")
                return
            }

            sessionQueue.asyncAfter(deadline: .now() + Self.configureRetryDelay) { [weak self] in
                self?.configureSessionLocked(previewView: previewView, attempt: attempt + 1)
            }
        }

        private func startSessionLocked(attempt: Int = 0) {
            guard !isDetached, !session.isRunning else { return }

            session.startRunning()
            guard !session.isRunning, attempt < Self.maxConfigureAttempts else { return }

            sessionQueue.asyncAfter(deadline: .now() + Self.configureRetryDelay) { [weak self] in
                self?.startSessionLocked(attempt: attempt + 1)
            }
        }

        func metadataOutput(
            _ output: AVCaptureMetadataOutput,
            didOutput metadataObjects: [AVMetadataObject],
            from connection: AVCaptureConnection
        ) {
            guard isScanningEnabled, !isProcessingCode else { return }
            guard let object = metadataObjects.first as? AVMetadataMachineReadableCodeObject,
                  object.type == .qr,
                  let value = object.stringValue
            else {
                return
            }

            isProcessingCode = true
            onCode(value)
        }

        /// UIViewRepresentable may call back during `updateUIView`; defer to the next run loop.
        private func deliverReady() {
            DispatchQueue.main.async { [onReady] in
                onReady()
            }
        }

        private func deliverError(_ message: String) {
            DispatchQueue.main.async { [onError] in
                onError(message)
            }
        }
    }
}

final class ScannerPreviewView: UIView {

    var previewLayer: AVCaptureVideoPreviewLayer? {
        didSet {
            oldValue?.removeFromSuperlayer()
            if let previewLayer {
                layer.addSublayer(previewLayer)
                setNeedsLayout()
            }
        }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        previewLayer?.frame = bounds
    }
}
