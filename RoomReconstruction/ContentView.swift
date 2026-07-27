//
//  ContentView.swift
//  RoomReconstruction
//

import SwiftUI

struct ContentView: View {

    @Environment(\.scenePhase) private var scenePhase
    @State private var coordinator = RoomFlowCoordinator()
    @State private var arServiceContainer = ARServiceContainer()
    @State private var showPairing = false
    @State private var handoffTask: Task<Void, Never>?

    var body: some View {
        Group {
            if coordinator.showsLegacyScanningUI {
                legacyScanningView
            } else {
                flowSceneView
            }
        }
        .onChange(of: scenePhase) { _, newPhase in
            guard !showPairing else { return }
            switch newPhase {
            case .active:
                handoffTask?.cancel()
                handoffTask = Task { @MainActor in
                    await arServiceContainer.endBackgroundPause()
                }
            case .background:
                arServiceContainer.beginBackgroundPause()
            case .inactive:
                break
            @unknown default:
                break
            }
        }
    }

    @ViewBuilder
    private var flowSceneView: some View {
        switch coordinator.scene {
        case .connect:
            FlowConnectView(onConnected: handleConnectSucceeded)
        case .home:
            FlowHomePlaceholderView(onOpenLegacy: coordinator.showLegacyScanning)
        case .setup:
            if let stage = coordinator.setupStage {
                FlowSetupPlaceholderView(
                    stage: stage,
                    onOpenLegacy: coordinator.showLegacyScanning
                )
            }
        case .live:
            FlowLivePlaceholderView(onOpenLegacy: coordinator.showLegacyScanning)
        }
    }

    private var legacyScanningView: some View {
        ScanningView(
            arServiceContainer: arServiceContainer,
            onConnect: beginQRPairing,
            onDisconnect: disconnectFromServer
        )
        .fullScreenCover(isPresented: $showPairing) {
            ServerPairingView(
                onConnected: { roomURL in
                    arServiceContainer.roomBatchSync.remoteURLString = roomURL
                    arServiceContainer.roomBatchSync.autoFlushEnabled = true
                    showPairing = false
                },
                onDismiss: { showPairing = false },
                onPairingEnded: finishQRPairing
            )
        }
    }

    private func beginQRPairing() {
        handoffTask?.cancel()
        handoffTask = Task { @MainActor in
            arServiceContainer.beginQRPairingPause()
            try? await Task.sleep(for: .milliseconds(300))
            guard !Task.isCancelled else { return }
            showPairing = true
        }
    }

    /// Called only after the pairing UI (and QR capture session, if any) has torn down.
    private func finishQRPairing() {
        handoffTask?.cancel()
        handoffTask = Task { @MainActor in
            await arServiceContainer.endQRPairingPause()
        }
    }

    private func disconnectFromServer() {
        arServiceContainer.roomBatchSync.remoteURLString = ""
        arServiceContainer.roomBatchSync.autoFlushEnabled = false
    }

    private func handleConnectSucceeded(roomURL: String) {
        arServiceContainer.roomBatchSync.remoteURLString = roomURL
        arServiceContainer.roomBatchSync.autoFlushEnabled = true
        coordinator.connectSucceeded()
    }
}

#Preview {
    ContentView()
}
