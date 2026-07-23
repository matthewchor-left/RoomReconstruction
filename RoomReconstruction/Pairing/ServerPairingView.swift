//
//  ServerPairingView.swift
//  RoomReconstruction
//

import SwiftUI

struct ServerPairingView: View {

    let onConnected: (String) -> Void
    let onDismiss: () -> Void

    @State private var statusText = "Point your camera at the QR code on your computer"
    @State private var errorText: String?
    @State private var isVerifying = false
    @State private var isScannerEnabled = true
    @State private var verifyTask: Task<Void, Never>?

    var body: some View {
        ZStack {
            QRCodeScannerView(
                isScanningEnabled: isScannerEnabled,
                onCode: handleScannedCode,
                onError: handleScannerError,
                onReady: handleScannerReady
            )
            .ignoresSafeArea()

            LinearGradient(
                colors: [.black.opacity(0.55), .clear, .black.opacity(0.7)],
                startPoint: .top,
                endPoint: .bottom
            )
            .ignoresSafeArea()

            VStack(spacing: 20) {
                HStack {
                    Button(action: onDismiss) {
                        Image(systemName: "xmark")
                            .font(.body.weight(.semibold))
                            .foregroundStyle(.white)
                            .frame(width: 36, height: 36)
                            .background(.black.opacity(0.45))
                            .clipShape(Circle())
                    }
                    .accessibilityLabel("Close")

                    Spacer()
                }
                .padding(.horizontal, 16)
                .padding(.top, 8)

                VStack(spacing: 8) {
                    Text("Connect to viewer")
                        .font(.title2.weight(.semibold))
                        .foregroundStyle(.white)

                    Text(statusText)
                        .font(.subheadline)
                        .foregroundStyle(.white.opacity(0.9))
                        .multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(.top, 8)

                Spacer()

                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .strokeBorder(.white.opacity(0.9), lineWidth: 2)
                    .frame(width: 240, height: 240)
                    .overlay {
                        if isVerifying {
                            ProgressView()
                                .tint(.white)
                        }
                    }

                Spacer()

                VStack(alignment: .leading, spacing: 8) {
                    Text("The QR code should encode a URL like:")
                        .font(.caption)
                        .foregroundStyle(.white.opacity(0.8))

                    Text("http://<your-computer-ip>:9527/api/v1/room")
                        .font(.caption.monospaced())
                        .foregroundStyle(.white)
                        .fixedSize(horizontal: false, vertical: true)

                    Text("Allow Local Network access when iOS prompts. Mac and iPhone must be on the same Wi-Fi.")
                        .font(.caption2)
                        .foregroundStyle(.white.opacity(0.75))
                        .fixedSize(horizontal: false, vertical: true)

                    if let errorText {
                        Text(errorText)
                            .font(.caption)
                            .foregroundStyle(.red.opacity(0.95))
                            .fixedSize(horizontal: false, vertical: true)
                            .padding(.top, 4)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(16)
                .background(.black.opacity(0.35))
                .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                .padding(.horizontal, 16)
                .padding(.bottom, 32)
            }
        }
        .onDisappear {
            verifyTask?.cancel()
            verifyTask = nil
        }
    }

    private func handleScannedCode(_ code: String) {
        guard !isVerifying else { return }

        guard let roomURL = RoomServerURL.parseRoomEndpoint(code) else {
            errorText = RoomBatchSyncError.invalidRoomURL.localizedDescription
            resetScanner()
            return
        }

        isVerifying = true
        isScannerEnabled = false
        errorText = nil
        statusText = "Checking server…"

        verifyTask?.cancel()
        verifyTask = Task {
            do {
                try await RoomBatchSync.verifyConnection(roomURL: roomURL)
                guard !Task.isCancelled else { return }
                await MainActor.run {
                    onConnected(roomURL.absoluteString)
                }
            } catch {
                guard !Task.isCancelled else { return }
                await MainActor.run {
                    isVerifying = false
                    statusText = "Point your camera at the QR code on your computer"
                    errorText = error.localizedDescription
                    resetScanner()
                }
            }
        }
    }

    private func handleScannerError(_ message: String) {
        isScannerEnabled = false
        statusText = "QR scanner unavailable"
        errorText = message
    }

    private func handleScannerReady() {
        guard !isVerifying else { return }
        statusText = "Point your camera at the QR code on your computer"
        errorText = nil
    }

    private func resetScanner() {
        isScannerEnabled = false
        DispatchQueue.main.async {
            isScannerEnabled = true
        }
    }
}

#Preview {
    ServerPairingView(onConnected: { _ in }, onDismiss: {})
}
