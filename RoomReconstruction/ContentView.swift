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
                ARViewContainer(
                    arServiceContainer: arServiceContainer,
                    onTap: setupTapHandler
                )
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
                    FlowSetupView(
                        stage: stage,
                        arServiceContainer: arServiceContainer,
                        canGoBack: coordinator.canGoBackInSetup(),
                        onContinue: advanceSetupStage,
                        onConfirmFloor: confirmFloorAndAdvance,
                        onConfirmScreen: confirmScreenAndAdvance,
                        onFinishPlayingArea: finishPlayingAreaAndEnterLive,
                        onBack: goBackInSetup,
                        onAbortToHome: abortSetupRunToHome,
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
        .onChange(of: coordinator.showsLegacyScanningUI) { _, _ in
            applyFlowStagePolicy()
        }
        .onChange(of: coordinator.scene) { _, newScene in
            applyFlowStagePolicy()
            if !newScene.mountsARView {
                pendingMapLoadTask?.cancel()
                pendingMapLoadTask = nil
            }
        }
        .onChange(of: coordinator.setupStage) { _, newStage in
            applyFlowStagePolicy()
            schedulePendingMapLoadIfNeeded(for: newStage)
            handleSetupStageEntry(newStage)
        }
        .onChange(of: arServiceContainer.isARSessionActive) { _, isActive in
            guard isActive else { return }
            applyFlowStagePolicy()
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
        applyFlowStagePolicy()
    }

    private func beginLoadedSetupRun(mapID: String) {
        coordinator.startLoadedSetupRun(mapID: mapID)
        applyFlowStagePolicy()
        schedulePendingMapLoadIfNeeded(for: .relocalizing)
    }

    private var setupTapHandler: ((CGPoint) -> Void)? {
        guard coordinator.scene == .setup, let stage = coordinator.setupStage else { return nil }
        switch stage {
        case .floorSelect:
            return { point in
                _ = arServiceContainer.planeDetection.selectFloorAtScreenPoint(point)
            }
        case .screenSelect:
            return { point in
                _ = arServiceContainer.planeDetection.selectScreenAtScreenPoint(point)
            }
        default:
            return nil
        }
    }

    private func confirmScreenAndAdvance() {
        guard arServiceContainer.confirmScreenAndSync() else { return }
        coordinator.advanceSetupStage()
        applyFlowStagePolicy()
    }

    private func finishPlayingAreaAndEnterLive() {
        if arServiceContainer.playingAreaCapture.state == .capturing {
            arServiceContainer.playingAreaCapture.stop()
        }
        guard arServiceContainer.playingAreaCapture.state == .completed else { return }
        guard arServiceContainer.confirmPlayingAreaAndSync() else { return }
        coordinator.enterLive()
        applyFlowStagePolicy()
    }

    private func advanceSetupStage() {
        coordinator.advanceSetupStage()
        applyFlowStagePolicy()
    }

    private func goBackInSetup() {
        coordinator.goBackInSetup()
        arServiceContainer.applyInvalidatedConfirmationStages(coordinator.invalidatedConfirmationStages)
        applyFlowStagePolicy()
    }

    private func confirmFloorAndAdvance() {
        guard arServiceContainer.confirmFloorAndSync() else { return }
        coordinator.advanceSetupStage()
        applyFlowStagePolicy()
    }

    private func handleSetupStageEntry(_ stage: SetupStage?) {
        guard stage == .floorSelect,
              coordinator.setupRunKind == .load,
              arServiceContainer.hasPendingLoadedMapState else {
            return
        }
        arServiceContainer.resumeLiveMapSync()
        applyFlowStagePolicy()
    }

    private func abortSetupRunToHome() {
        pendingMapLoadTask?.cancel()
        pendingMapLoadTask = nil
        arServiceContainer.stop()
        coordinator.abortSetupRunToHome()
        applyFlowStagePolicy()
    }

    private func applyFlowStagePolicy() {
        arServiceContainer.applyStagePolicy(
            scene: coordinator.scene,
            setupStage: coordinator.setupStage,
            legacyAprilTagEnabled: coordinator.showsLegacyScanningUI
        )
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
                applyFlowStagePolicy()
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
