//
//  QRCodeScannerView.swift
//  RoomReconstruction
//

import AVFoundation
import SwiftUI
import UIKit

struct QRCodeScannerView: UIViewRepresentable {

    let isScanningEnabled: Bool
    let onCode: (String) -> Void
    let onError: (String) -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(onCode: onCode, onError: onError)
    }

    func makeUIView(context: Context) -> ScannerPreviewView {
        let view = ScannerPreviewView()
        context.coordinator.attach(to: view)
        return view
    }

    func updateUIView(_ uiView: ScannerPreviewView, context: Context) {
        context.coordinator.setScanningEnabled(isScanningEnabled)
    }

    static func dismantleUIView(_ uiView: ScannerPreviewView, coordinator: Coordinator) {
        coordinator.detach()
    }

    final class Coordinator: NSObject, AVCaptureMetadataOutputObjectsDelegate {

        private let session = AVCaptureSession()
        private var previewLayer: AVCaptureVideoPreviewLayer?
        private let onCode: (String) -> Void
        private let onError: (String) -> Void
        private var isScanningEnabled = true
        private var isProcessingCode = false

        init(onCode: @escaping (String) -> Void, onError: @escaping (String) -> Void) {
            self.onCode = onCode
            self.onError = onError
        }

        func attach(to view: ScannerPreviewView) {
            switch AVCaptureDevice.authorizationStatus(for: .video) {
            case .authorized:
                configureSessionIfNeeded(previewView: view)
            case .notDetermined:
                AVCaptureDevice.requestAccess(for: .video) { [weak self] granted in
                    DispatchQueue.main.async {
                        if granted {
                            self?.configureSessionIfNeeded(previewView: view)
                        } else {
                            self?.onError("Camera access is required to scan the viewer QR code. Enable it in Settings.")
                        }
                    }
                }
            case .denied, .restricted:
                onError("Camera access is required to scan the viewer QR code. Enable it in Settings.")
            @unknown default:
                onError("Camera access is unavailable.")
            }
        }

        func detach() {
            if session.isRunning {
                session.stopRunning()
            }
            previewLayer?.removeFromSuperlayer()
            previewLayer = nil
        }

        func setScanningEnabled(_ enabled: Bool) {
            isScanningEnabled = enabled
            if enabled {
                isProcessingCode = false
            }
        }

        private func configureSessionIfNeeded(previewView: ScannerPreviewView) {
            guard previewLayer == nil else {
                if !session.isRunning {
                    DispatchQueue.global(qos: .userInitiated).async { [weak self] in
                        self?.session.startRunning()
                    }
                }
                return
            }

            session.beginConfiguration()
            session.sessionPreset = .high

            guard let device = AVCaptureDevice.default(for: .video),
                  let input = try? AVCaptureDeviceInput(device: device),
                  session.canAddInput(input)
            else {
                session.commitConfiguration()
                onError("Could not access the camera for QR scanning.")
                return
            }
            session.addInput(input)

            let output = AVCaptureMetadataOutput()
            guard session.canAddOutput(output) else {
                session.commitConfiguration()
                onError("Could not configure QR scanning.")
                return
            }
            session.addOutput(output)
            output.setMetadataObjectsDelegate(self, queue: DispatchQueue.main)
            output.metadataObjectTypes = [.qr]
            session.commitConfiguration()

            let layer = AVCaptureVideoPreviewLayer(session: session)
            layer.videoGravity = .resizeAspectFill
            previewView.previewLayer = layer

            DispatchQueue.global(qos: .userInitiated).async { [weak self] in
                self?.session.startRunning()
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
