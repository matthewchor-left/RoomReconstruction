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

    func makeCoordinator() -> Coordinator {
        Coordinator(onCode: onCode)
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
        private var isScanningEnabled = true
        private var isProcessingCode = false

        init(onCode: @escaping (String) -> Void) {
            self.onCode = onCode
        }

        func attach(to view: ScannerPreviewView) {
            switch AVCaptureDevice.authorizationStatus(for: .video) {
            case .authorized:
                configureSessionIfNeeded(previewView: view)
            case .notDetermined:
                AVCaptureDevice.requestAccess(for: .video) { [weak self] granted in
                    guard granted else { return }
                    DispatchQueue.main.async {
                        self?.configureSessionIfNeeded(previewView: view)
                    }
                }
            default:
                break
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
                return
            }
            session.addInput(input)

            let output = AVCaptureMetadataOutput()
            guard session.canAddOutput(output) else {
                session.commitConfiguration()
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
