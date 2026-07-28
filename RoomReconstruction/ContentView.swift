//
//  ContentView.swift
//  RoomReconstruction
//

import SwiftUI

struct ContentView: View {

    @Environment(\.scenePhase) private var scenePhase
    @State private var coordinator = RoomFlowCoordinator()
    @State private var arServiceContainer = ARServiceContainer()
    @State private var handoffTask: Task<Void, Never>?
    @State private var pendingMapLoadTask: Task<Void, Never>?
    @State private var mapLoadError: String?

    var body: some View {
        flowSceneView
            .onChange(of: scenePhase) { _, newPhase in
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

            if coordinator.scene == .setup, coordinator.setupStage == .playingArea {
                AimingCenterReticle(validity: arServiceContainer.playingAreaCapture.aimValidity)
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
                    onDisconnect: disconnectToConnect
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
                        onAbortToHome: abortSetupRunToHome
                    )
                }
            case .live:
                FlowLiveView(
                    arServiceContainer: arServiceContainer,
                    onDisconnect: disconnectToConnect
                )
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
            setupStage: coordinator.setupStage
        )
    }

    private func disconnectToConnect() {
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
