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
    @State private var pendingMapLoadTask: Task<Void, Never>?
    @State private var mapLoadError: String?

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
        ZStack {
            if coordinator.scene.mountsARView {
                ARViewContainer(arServiceContainer: arServiceContainer)
                    .ignoresSafeArea()
            }

            switch coordinator.scene {
            case .connect:
                FlowConnectView(onConnected: handleConnectSucceeded)
            case .home:
                FlowHomeView(
                    serverURL: arServiceContainer.roomBatchSync.remoteURLString,
                    listSavedMaps: arServiceContainer.listSavedMaps,
                    onCreateNewMap: beginCreateSetupRun,
                    onLoadMap: beginLoadedSetupRun,
                    onDisconnect: disconnectFromHome,
                    onOpenLegacy: coordinator.showLegacyScanning
                )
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
        .alert("Could not load map", isPresented: mapLoadErrorPresented) {
            Button("OK", role: .cancel) {
                mapLoadError = nil
            }
        } message: {
            Text(mapLoadError ?? "")
        }
        .onChange(of: coordinator.scene) { _, newScene in
            if !newScene.mountsARView {
                pendingMapLoadTask?.cancel()
                pendingMapLoadTask = nil
            }
        }
        .onChange(of: coordinator.setupStage) { _, newStage in
            schedulePendingMapLoadIfNeeded(for: newStage)
        }
        .onChange(of: arServiceContainer.isARSessionActive) { _, isActive in
            guard isActive else { return }
            schedulePendingMapLoadIfNeeded(for: coordinator.setupStage)
        }
    }

    private var mapLoadErrorPresented: Binding<Bool> {
        Binding(
            get: { mapLoadError != nil },
            set: { isPresented in
                if !isPresented {
                    mapLoadError = nil
                }
            }
        )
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

    private func beginCreateSetupRun() {
        coordinator.startCreateSetupRun()
    }

    private func beginLoadedSetupRun(mapID: String) {
        coordinator.startLoadedSetupRun(mapID: mapID)
        schedulePendingMapLoadIfNeeded(for: .relocalizing)
    }

    private func disconnectFromHome() {
        pendingMapLoadTask?.cancel()
        pendingMapLoadTask = nil
        arServiceContainer.stop()
        disconnectFromServer()
        coordinator.disconnect()
    }

    private func schedulePendingMapLoadIfNeeded(for stage: SetupStage?) {
        guard coordinator.scene == .setup,
              stage == .relocalizing,
              let mapID = coordinator.pendingLoadMapID,
              arServiceContainer.isARSessionActive
        else { return }

        pendingMapLoadTask?.cancel()
        pendingMapLoadTask = Task { @MainActor in
            do {
                _ = try await arServiceContainer.loadRoomMap(id: mapID)
                guard !Task.isCancelled else { return }
                coordinator.clearPendingLoadMapID()
            } catch {
                guard !Task.isCancelled else { return }
                mapLoadError = error.localizedDescription
                arServiceContainer.stop()
                coordinator.abortSetupRunToHome()
            }
        }
    }
}

#Preview {
    ContentView()
}
