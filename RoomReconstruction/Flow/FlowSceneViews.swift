//
//  FlowSceneViews.swift
//  RoomReconstruction
//

import ARKit
import SwiftUI

struct FlowConnectView: View {
    let onConnected: (String) -> Void

    var body: some View {
        ServerPairingView(
            allowsDismiss: false,
            onConnected: onConnected,
            onDismiss: {},
            onPairingEnded: {}
        )
    }
}

struct FlowHomeView: View {
    let serverURL: String
    let listSavedMaps: () throws -> [RoomMapManifest]
    let onCreateNewMap: () -> Void
    let onLoadMap: (String) -> Void
    let onDisconnect: () -> Void

    @State private var showLoadMapSheet = false
    @State private var savedMaps: [RoomMapManifest] = []
    @State private var mapPendingLoad: RoomMapManifest?
    @State private var showLoadConfirm = false
    @State private var listMapsError: String?

    var body: some View {
        VStack(spacing: 24) {
            Text("Home")
                .font(.largeTitle.bold())

            VStack(alignment: .leading, spacing: 8) {
                Text("Connected to")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)

                Text(serverURL)
                    .font(.caption.monospaced())
                    .foregroundStyle(.primary)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(16)
            .background(.ultraThinMaterial)
            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))

            Button("Create new map", action: onCreateNewMap)
                .buttonStyle(.borderedProminent)
                .frame(maxWidth: .infinity)

            Button("Load saved map") {
                listMapsError = nil
                refreshSavedMaps()
                showLoadMapSheet = true
            }
            .buttonStyle(.bordered)
            .frame(maxWidth: .infinity)

            Button("Disconnect", role: .destructive, action: onDisconnect)
                .buttonStyle(.bordered)
                .frame(maxWidth: .infinity)

            if let listMapsError {
                Text(listMapsError)
                    .font(.caption)
                    .foregroundStyle(.red)
                    .multilineTextAlignment(.center)
            }

            Spacer()
        }
        .padding()
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(.systemBackground))
        .sheet(isPresented: $showLoadMapSheet) {
            LoadRoomMapSheet(
                maps: savedMaps,
                onLoad: { map in
                    showLoadMapSheet = false
                    mapPendingLoad = map
                    showLoadConfirm = true
                },
                onCancel: {
                    showLoadMapSheet = false
                }
            )
        }
        .confirmationDialog(
            "Load saved map?",
            isPresented: $showLoadConfirm,
            presenting: mapPendingLoad
        ) { map in
            Button("Load \"\(map.displayName)\"", role: .destructive) {
                mapPendingLoad = nil
                onLoadMap(map.id)
            }
            Button("Cancel", role: .cancel) {
                mapPendingLoad = nil
            }
        } message: { map in
            Text("This starts a loaded setup run and relocalizes ARKit from \"\(map.displayName)\".")
        }
    }

    private func refreshSavedMaps() {
        do {
            savedMaps = try listSavedMaps()
        } catch {
            savedMaps = []
            listMapsError = error.localizedDescription
        }
    }
}

struct FlowSetupView: View {
    let stage: SetupStage
    @Bindable var arServiceContainer: ARServiceContainer
    let canGoBack: Bool
    let onContinue: () -> Void
    let onConfirmFloor: () -> Void
    let onConfirmScreen: () -> Void
    let onFinishPlayingArea: () -> Void
    let onBack: () -> Void
    let onAbortToHome: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            Spacer()

            Group {
                switch stage {
                case .scanning:
                    FlowScanningStageView(arServiceContainer: arServiceContainer)
                case .relocalizing:
                    FlowRelocalizingStageView(arServiceContainer: arServiceContainer)
                case .floorSelect:
                    FlowFloorSelectStageView(arServiceContainer: arServiceContainer)
                case .screenSelect:
                    FlowScreenSelectStageView(arServiceContainer: arServiceContainer)
                case .playingArea:
                    FlowPlayingAreaStageView(arServiceContainer: arServiceContainer)
                }
            }
            .padding(.horizontal)

            setupControls
                .padding()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    @ViewBuilder
    private var setupControls: some View {
        switch stage {
        case .scanning, .relocalizing:
            HStack(spacing: 12) {
                Button("Back", action: onBack)
                    .buttonStyle(.bordered)
                    .disabled(!canGoBack)

                Button("Home", action: onAbortToHome)
                    .buttonStyle(.bordered)

                Button("Continue", action: onContinue)
                    .buttonStyle(.borderedProminent)
                    .disabled(!canContinue)
            }
        case .floorSelect:
            HStack(spacing: 12) {
                Button("Back", action: onBack)
                    .buttonStyle(.bordered)
                    .disabled(!canGoBack)

                Button("Home", action: onAbortToHome)
                    .buttonStyle(.bordered)

                Button("Confirm floor", action: onConfirmFloor)
                    .buttonStyle(.borderedProminent)
                    .disabled(!canConfirmFloor)
            }
        case .screenSelect:
            HStack(spacing: 12) {
                Button("Back", action: onBack)
                    .buttonStyle(.bordered)
                    .disabled(!canGoBack)

                Button("Home", action: onAbortToHome)
                    .buttonStyle(.bordered)

                Button("Confirm screen", action: onConfirmScreen)
                    .buttonStyle(.borderedProminent)
                    .disabled(!canConfirmScreen)
            }
        case .playingArea:
            HStack(spacing: 12) {
                Button("Back", action: onBack)
                    .buttonStyle(.bordered)
                    .disabled(!canGoBack)

                Button("Home", action: onAbortToHome)
                    .buttonStyle(.bordered)

                playingAreaActionButtons
            }
        }
    }

    private var canContinue: Bool {
        switch stage {
        case .scanning:
            arServiceContainer.isScanComplete
        case .relocalizing:
            arServiceContainer.isTrackingNormal && !arServiceContainer.isRestoringMap
        default:
            false
        }
    }

    private var canConfirmFloor: Bool {
        arServiceContainer.planeDetection.hasFloorCandidate
    }

    private var canConfirmScreen: Bool {
        arServiceContainer.planeDetection.hasScreenCandidate
    }

    @ViewBuilder
    private var playingAreaActionButtons: some View {
        let capture = arServiceContainer.playingAreaCapture
        let confirmedFloor = arServiceContainer.planeDetection.state.selectedFloor

        switch capture.state {
        case .idle:
            Button("Start") {
                if let confirmedFloor {
                    capture.start(floor: confirmedFloor)
                }
            }
            .buttonStyle(.borderedProminent)
            .disabled(confirmedFloor == nil)
        case .capturing:
            Button("Stop", action: onFinishPlayingArea)
                .buttonStyle(.borderedProminent)

            Button("Cancel", role: .destructive) {
                capture.cancel()
            }
            .buttonStyle(.bordered)
        case .completed:
            Button("Enter Live", action: onFinishPlayingArea)
                .buttonStyle(.borderedProminent)

            Button("Reset") {
                capture.reset()
            }
            .buttonStyle(.bordered)
        }
    }
}

struct FlowPlayingAreaStageView: View {
    @Bindable var arServiceContainer: ARServiceContainer

    private var capture: PlayingAreaCaptureService {
        arServiceContainer.playingAreaCapture
    }

    private var planeState: PlaneDetectionState {
        arServiceContainer.planeDetection.state
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Playing area")
                .font(.largeTitle.bold())

            playingAreaGuidanceCard

            VStack(alignment: .leading, spacing: 10) {
                Text("Capture status")
                    .font(.subheadline.weight(.semibold))

                checklistRow(
                    title: "Confirmed floor",
                    isComplete: planeState.selectedFloor != nil,
                    detail: planeState.selectedFloor.map { floorSummary($0) }
                        ?? "Confirm a floor before tracing the boundary"
                )

                checklistRow(
                    title: "Boundary trace",
                    isComplete: capture.state == .completed,
                    detail: capture.statusText
                )

                if capture.state != .idle {
                    Text("\(capture.vertices.count) boundary points")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(16)
            .background(.ultraThinMaterial)
            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        }
    }

    private var playingAreaGuidanceCard: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Outline the play zone")
                .font(.subheadline.weight(.semibold))

            Text("Aim the center reticle at the floor and trace the boundary.")
            Text("Green means the aim hits the confirmed floor within 5 m.")
            Text("Tap Start to record, then Stop when the outline is complete.")
        }
        .font(.caption)
        .foregroundStyle(.secondary)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .background(.ultraThinMaterial)
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    private func floorSummary(_ floor: FloorPlaneInfo) -> String {
        String(
            format: "%@  %.2f × %.2f m  y=%.2f m",
            floor.classificationLabel,
            floor.width,
            floor.depth,
            floor.height
        )
    }
}

struct AimingCenterReticle: View {
    let validity: PlayingAreaAimValidity

    var body: some View {
        ZStack {
            Circle()
                .strokeBorder(color, lineWidth: 2)
                .frame(width: 28, height: 28)

            Circle()
                .fill(color)
                .frame(width: 4, height: 4)
        }
        .allowsHitTesting(false)
    }

    private var color: Color {
        switch validity {
        case .valid:
            return .green
        case .invalid:
            return .red
        case .noFloor:
            return .gray
        }
    }
}

struct FlowScreenSelectStageView: View {
    @Bindable var arServiceContainer: ARServiceContainer

    private var planeState: PlaneDetectionState {
        arServiceContainer.planeDetection.state
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Screen select")
                .font(.largeTitle.bold())

            screenGuidanceCard

            VStack(alignment: .leading, spacing: 10) {
                Text("Screen status")
                    .font(.subheadline.weight(.semibold))

                checklistRow(
                    title: "Selected plane",
                    isComplete: planeState.candidateScreen != nil,
                    detail: planeState.candidateScreen.map { screenSummary($0) }
                        ?? "Tap a vertical plane in the view"
                )

                Text(planeState.statusText)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(16)
            .background(.ultraThinMaterial)
            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        }
    }

    private var screenGuidanceCard: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Choose the display wall")
                .font(.subheadline.weight(.semibold))

            Text("Tap the vertical plane where the screen sits.")
            Text("The solid teal outline marks your selected screen plane.")
            Text("Tap Confirm screen when the selection is correct.")
        }
        .font(.caption)
        .foregroundStyle(.secondary)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .background(.ultraThinMaterial)
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    private func screenSummary(_ screen: ScreenPlaneInfo) -> String {
        String(
            format: "%@  %.2f × %.2f m",
            screen.classificationLabel,
            screen.width,
            screen.height
        )
    }
}

struct FlowScanningStageView: View {
    @Bindable var arServiceContainer: ARServiceContainer

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Scanning")
                .font(.largeTitle.bold())

            scanningGuidanceCard

            VStack(alignment: .leading, spacing: 10) {
                Text("Scan complete checklist")
                    .font(.subheadline.weight(.semibold))

                checklistRow(
                    title: "Tracking normal",
                    isComplete: arServiceContainer.isTrackingNormal,
                    detail: TrackingStateLabel.displayValue(arServiceContainer.featurePointCloud.trackingState)
                )
                checklistRow(
                    title: "World map mapped",
                    isComplete: arServiceContainer.featurePointCloud.worldMappingStatus == .mapped,
                    detail: WorldMappingStatusLabel.displayValue(
                        arServiceContainer.featurePointCloud.worldMappingStatus
                    )
                )
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(16)
            .background(.ultraThinMaterial)
            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        }
    }

    private var scanningGuidanceCard: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("How to scan")
                .font(.subheadline.weight(.semibold))

            Text("Move slowly and cover the whole room.")
            Text("Point at floors and walls from different angles.")
            Text("Keep the room well lit.")
        }
        .font(.caption)
        .foregroundStyle(.secondary)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .background(.ultraThinMaterial)
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
    }
}

struct FlowFloorSelectStageView: View {
    @Bindable var arServiceContainer: ARServiceContainer

    private var planeState: PlaneDetectionState {
        arServiceContainer.planeDetection.state
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Floor select")
                .font(.largeTitle.bold())

            floorGuidanceCard

            VStack(alignment: .leading, spacing: 10) {
                Text("Floor status")
                    .font(.subheadline.weight(.semibold))

                checklistRow(
                    title: "Suggested floor",
                    isComplete: planeState.suggestedFloor != nil,
                    detail: planeState.suggestedFloor.map { floorSummary($0) } ?? "Scanning horizontal planes…"
                )
                checklistRow(
                    title: "Selected plane",
                    isComplete: planeState.candidateFloor != nil,
                    detail: planeState.candidateFloor.map { floorSummary($0) } ?? "Tap a horizontal plane in the view"
                )

                Text(planeState.statusText)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(16)
            .background(.ultraThinMaterial)
            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        }
    }

    private var floorGuidanceCard: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Choose the play-area floor")
                .font(.subheadline.weight(.semibold))

            Text("The default selection is the classifier suggestion until you tap another plane.")
            Text("Tap a different horizontal plane if needed.")
            Text("Tap Confirm floor when the selection is correct.")
        }
        .font(.caption)
        .foregroundStyle(.secondary)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .background(.ultraThinMaterial)
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    private func floorSummary(_ floor: FloorPlaneInfo) -> String {
        String(
            format: "%@  %.2f × %.2f m  y=%.2f m",
            floor.classificationLabel,
            floor.width,
            floor.depth,
            floor.height
        )
    }
}

struct FlowRelocalizingStageView: View {
    @Bindable var arServiceContainer: ARServiceContainer

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Relocalizing")
                .font(.largeTitle.bold())

            relocalizingGuidanceCard

            VStack(alignment: .leading, spacing: 10) {
                Text("Tracking status")
                    .font(.subheadline.weight(.semibold))

                if arServiceContainer.isRestoringMap {
                    HStack(spacing: 8) {
                        ProgressView()
                            .controlSize(.small)
                        Text("Loading saved map…")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }

                checklistRow(
                    title: "Tracking normal",
                    isComplete: arServiceContainer.isTrackingNormal,
                    detail: TrackingStateLabel.displayValue(arServiceContainer.featurePointCloud.trackingState)
                )
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(16)
            .background(.ultraThinMaterial)
            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        }
    }

    private var relocalizingGuidanceCard: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Align with the saved map")
                .font(.subheadline.weight(.semibold))

            Text("Walk to a familiar part of the room.")
            Text("Point at distinctive features from the saved scan.")
            Text("Hold steady until tracking stabilizes.")
        }
        .font(.caption)
        .foregroundStyle(.secondary)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .background(.ultraThinMaterial)
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
    }
}

private func checklistRow(title: String, isComplete: Bool, detail: String) -> some View {
    HStack(alignment: .top, spacing: 10) {
        Image(systemName: isComplete ? "checkmark.circle.fill" : "circle")
            .foregroundStyle(isComplete ? .green : .secondary)

        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .font(.subheadline)
            Text(detail)
                .font(.caption)
                .foregroundStyle(.secondary)
        }

        Spacer(minLength: 0)

        Text(isComplete ? "Ready" : "Waiting")
            .font(.caption.weight(.semibold))
            .foregroundStyle(isComplete ? .green : .secondary)
    }
}

struct FlowLiveView: View {
    @Bindable var arServiceContainer: ARServiceContainer
    let onDisconnect: () -> Void

    @State private var showSaveMapSheet = false
    @State private var isSavingMap = false
    @State private var mapSaveMessage: String?
    @State private var mapSaveError: String?

    var body: some View {
        @Bindable var syncService = arServiceContainer.roomBatchSync

        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    Text("Live")
                        .font(.largeTitle.bold())

                    liveSyncCard(autoFlushEnabled: $syncService.autoFlushEnabled, syncService: syncService)
                    liveBetaCalibrationCard(syncService: syncService)
                    liveSaveMapCard
                }
                .padding(.horizontal, 16)
                .padding(.top, 8)
                .padding(.bottom, 24)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .sheet(isPresented: $showSaveMapSheet) {
            SaveRoomMapSheet(
                defaultName: RoomMapNameFormatter.defaultName(),
                onSave: { name in
                    showSaveMapSheet = false
                    saveMap(named: name)
                },
                onCancel: {
                    showSaveMapSheet = false
                }
            )
        }
    }

    private func liveBetaCalibrationCard(syncService: RoomBatchSync) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("β calibration")
                .font(.headline)

            Text("Refine ankle-height β in Unity after setup. Requires Unity body-pose detection and room sync.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            HStack {
                Button("Calibrate β") {
                    Task {
                        await syncService.invokeBetaValueEstimator(container: arServiceContainer)
                    }
                }
                .buttonStyle(.borderedProminent)
                .disabled(syncService.isInvokingBetaCalibration || !syncService.isConnected)

                if syncService.isInvokingBetaCalibration {
                    ProgressView()
                        .controlSize(.small)
                }

                Spacer()
            }

            if syncService.isInvokingBetaCalibration {
                Text("Requesting β calibration…")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else if let error = syncService.lastBetaCalibrationError {
                Text("β calibration request failed: \(error)")
                    .font(.caption)
                    .foregroundStyle(.red)
                    .fixedSize(horizontal: false, vertical: true)
            } else if let requestDate = syncService.lastBetaCalibrationRequestDate {
                Text("β calibration requested: \(requestDate.formatted(date: .omitted, time: .standard))")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .background(.ultraThinMaterial)
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    private var liveSaveMapCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Saved maps")
                .font(.headline)

            Text("Save the current world map and all detections for a future session.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            HStack {
                Button("Save") {
                    mapSaveError = nil
                    mapSaveMessage = nil
                    showSaveMapSheet = true
                }
                .buttonStyle(.borderedProminent)
                .disabled(
                    !arServiceContainer.isARSessionActive
                        || isSavingMap
                        || arServiceContainer.isRestoringMap
                )

                if isSavingMap {
                    ProgressView()
                        .controlSize(.small)
                }

                Spacer()
            }

            if let mapSaveMessage {
                Text(mapSaveMessage)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            if let mapSaveError {
                Text(mapSaveError)
                    .font(.caption)
                    .foregroundStyle(.red)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .background(.ultraThinMaterial)
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    private func liveSyncCard(
        autoFlushEnabled: Binding<Bool>,
        syncService: RoomBatchSync
    ) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Circle()
                    .fill(syncStatusColor(syncService))
                    .frame(width: 10, height: 10)

                Text("Room sync")
                    .font(.headline)

                if syncService.isSyncing {
                    ProgressView()
                        .controlSize(.small)
                }
            }

            Text(syncService.remoteURLString)
                .font(.caption.monospaced())
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            Toggle("Auto sync every \(Int(syncService.flushInterval))s", isOn: autoFlushEnabled)

            HStack {
                Button("Sync now") {
                    Task {
                        await arServiceContainer.roomBatchSync.flush(
                            container: arServiceContainer,
                            force: true
                        )
                    }
                }
                .buttonStyle(.borderedProminent)
                .disabled(syncService.isSyncing)

                Button("Disconnect", role: .destructive, action: onDisconnect)
                    .buttonStyle(.bordered)

                Spacer()
            }

            Text("Pending point ops: \(arServiceContainer.pointSyncQueue.pendingCount)")
                .font(.caption)
                .foregroundStyle(.secondary)

            if let lastSyncLog = syncService.lastSyncLog {
                Text(lastSyncLog.logLine)
                    .font(.caption2.monospaced())
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            if let lastSyncDate = syncService.lastSyncDate {
                Text("Last sync: \(lastSyncDate.formatted(date: .omitted, time: .standard))")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else {
                Text("Not synced yet")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            if let error = syncService.lastSyncError {
                Text(error)
                    .font(.caption)
                    .foregroundStyle(.red)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .background(.ultraThinMaterial)
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    private func syncStatusColor(_ syncService: RoomBatchSync) -> Color {
        if !syncService.isConnected {
            return .gray
        }
        if syncService.isSyncing {
            return .orange
        }
        if syncService.lastSyncError != nil {
            return .red
        }
        if syncService.lastSyncDate != nil {
            return .green
        }
        return .gray
    }

    private func saveMap(named name: String) {
        isSavingMap = true
        mapSaveError = nil
        mapSaveMessage = nil

        Task {
            do {
                let manifest = try await arServiceContainer.saveRoomMap(named: name)
                await MainActor.run {
                    isSavingMap = false
                    mapSaveMessage = "Saved \"\(manifest.displayName)\"."
                }
            } catch {
                await MainActor.run {
                    isSavingMap = false
                    mapSaveError = error.localizedDescription
                }
            }
        }
    }
}
