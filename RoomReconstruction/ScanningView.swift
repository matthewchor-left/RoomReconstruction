//
//  ScanningView.swift
//  RoomReconstruction
//

import ARKit
import SwiftUI

struct ScanningView: View {

    let arServiceContainer: ARServiceContainer
    let onConnect: () -> Void
    let onDisconnect: () -> Void

    @State private var isUIVisible = true
    @State private var showSaveMapSheet = false
    @State private var showLoadMapSheet = false
    @State private var savedMaps: [RoomMapManifest] = []
    @State private var mapPendingLoad: RoomMapManifest?
    @State private var showLoadConfirm = false
    @State private var isSavingMap = false
    @State private var isLoadingMap = false
    @State private var mapSaveMessage: String?
    @State private var mapSaveError: String?

    private var planeState: PlaneDetectionState {
        arServiceContainer.planeDetection.state
    }

    private var featurePointCloud: FeaturePointCloudService {
        arServiceContainer.featurePointCloud
    }

    private var playingAreaCapture: PlayingAreaCaptureService {
        arServiceContainer.playingAreaCapture
    }

    private var objectState: ObjectDetectionState {
        arServiceContainer.objectDetection.state
    }

    private var screenState: ScreenDetectionState {
        arServiceContainer.screenDetection.state
    }

    private var roomBatchSync: RoomBatchSync {
        arServiceContainer.roomBatchSync
    }

    var body: some View {
        @Bindable var pointCloudService = arServiceContainer.featurePointCloud
        @Bindable var syncService = arServiceContainer.roomBatchSync

        ZStack {
            ARViewContainer(arServiceContainer: arServiceContainer)
                .ignoresSafeArea()

            VStack(spacing: 0) {
                HStack {
                    Spacer()
                    uiVisibilityButton
                }
                .padding(.horizontal, 16)
                .padding(.top, 8)

                if isUIVisible {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 12) {
                            roomSyncCard(
                                autoFlushEnabled: $syncService.autoFlushEnabled,
                                syncService: syncService
                            )
                            savedMapsCard
                            objectDetectionCard
                            screenDetectionCard
                            statusCard
                            playingAreaCard
                            planeColorLegend
                            featurePointControls(
                                showFramePoints: $pointCloudService.showFrameFeaturePoints,
                                showWorldMapPoints: $pointCloudService.showWorldMapFeaturePoints
                            )

                            if !planeState.floorDetected {
                                instructionCard
                            }
                        }
                        .padding(.horizontal, 16)
                        .padding(.top, 8)
                        .padding(.bottom, 24)
                    }
                    .transition(.opacity)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        }
        .animation(.easeInOut(duration: 0.2), value: isUIVisible)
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
                loadMap(id: map.id)
            }
            Button("Cancel", role: .cancel) {
                mapPendingLoad = nil
            }
        } message: { map in
            Text("This replaces the current session and relocalizes ARKit from the saved world map.")
        }
    }

    private var savedMapsCard: some View {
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
                        || isLoadingMap
                        || arServiceContainer.isRestoringMap
                )

                Button("Load") {
                    mapSaveError = nil
                    mapSaveMessage = nil
                    refreshSavedMaps()
                    showLoadMapSheet = true
                }
                .buttonStyle(.bordered)
                .disabled(
                    !arServiceContainer.isARSessionActive
                        || isSavingMap
                        || isLoadingMap
                        || arServiceContainer.isRestoringMap
                )

                if isSavingMap || isLoadingMap {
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

            if !arServiceContainer.liveMapSyncEnabled {
                Button("Resume scanning") {
                    arServiceContainer.resumeLiveMapSync()
                    mapSaveMessage = "Saved detections restored. Live plane and point sync resumed."
                }
                .buttonStyle(.bordered)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .background(.ultraThinMaterial)
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    private func refreshSavedMaps() {
        savedMaps = (try? arServiceContainer.listSavedMaps()) ?? []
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

    private func loadMap(id: String) {
        isLoadingMap = true
        mapSaveError = nil
        mapSaveMessage = nil
        mapPendingLoad = nil

        Task {
            do {
                let manifest = try await arServiceContainer.loadRoomMap(id: id)
                await MainActor.run {
                    isLoadingMap = false
                    mapSaveMessage = "Loaded \"\(manifest.displayName)\". Relocalize the room, then tap Resume scanning to restore saved detections."
                    refreshSavedMaps()
                }
            } catch {
                await MainActor.run {
                    isLoadingMap = false
                    mapSaveError = error.localizedDescription
                }
            }
        }
    }

    private var objectHeadline: String {
        if let detectedObject = objectState.detectedObject {
            return detectedObject.isTracked ? "Playground object" : "Playground object (lost)"
        }
        return objectState.isReferenceObjectLoaded ? "Object detection" : "Object detection (setup error)"
    }

    private var objectStatusColor: Color {
        guard objectState.isDetected else {
            return objectState.isReferenceObjectLoaded ? .gray : .red
        }
        return objectState.detectedObject?.isTracked == true ? .orange : .yellow
    }

    private var uiVisibilityButton: some View {
        Button {
            isUIVisible.toggle()
        } label: {
            Image(systemName: isUIVisible ? "eye.slash.fill" : "eye.fill")
                .font(.title3.weight(.semibold))
                .foregroundStyle(.primary)
                .frame(width: 44, height: 44)
                .background(.ultraThinMaterial)
                .clipShape(Circle())
        }
        .accessibilityLabel(isUIVisible ? "Hide UI" : "Show UI")
    }

    private var screenHeadline: String {
        if screenState.isHeld {
            return "External display (held)"
        }
        if let detectedScreen = screenState.detectedScreen {
            return detectedScreen.isTracked ? "External display" : "External display (lost)"
        }
        return screenState.isReferenceImageLoaded ? "Screen detection" : "Screen detection (setup error)"
    }

    private var screenStatusColor: Color {
        if screenState.isHeld {
            return .orange
        }
        guard screenState.isDetected else {
            return screenState.isReferenceImageLoaded ? .gray : .red
        }
        return screenState.detectedScreen?.isTracked == true ? .teal : .yellow
    }

    private var screenDetectionCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Circle()
                    .fill(screenStatusColor)
                    .frame(width: 10, height: 10)

                Text(screenHeadline)
                    .font(.headline)
            }

            Text(screenState.statusText)
                .font(.subheadline)
                .foregroundStyle(.primary)
                .fixedSize(horizontal: false, vertical: true)

            if let detectedScreen = screenState.detectedScreen {
                Text(String(
                    format: "%.0f\" diag  %.0f × %.0f cm%@",
                    detectedScreen.scaleEstimate.displayDiagonalM * 39.3701,
                    detectedScreen.displaySize.x * 100,
                    detectedScreen.displaySize.y * 100,
                    screenState.isHeld ? "  (held)" : (detectedScreen.isTracked ? "" : "  (tracking paused)")
                ))
                .font(.caption)
                .foregroundStyle(.secondary)
            } else if screenState.isReferenceImageLoaded {
                Text("Display size estimated from the AprilTag via ARKit auto scale")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .background(.ultraThinMaterial)
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    private var objectDetectionCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Circle()
                    .fill(objectStatusColor)
                    .frame(width: 10, height: 10)

                Text(objectHeadline)
                    .font(.headline)
            }

            Text(objectState.statusText)
                .font(.subheadline)
                .foregroundStyle(.primary)
                .fixedSize(horizontal: false, vertical: true)

            if let detectedObject = objectState.detectedObject {
                Text(String(
                    format: "%@  %.1f × %.1f × %.1f cm%@",
                    detectedObject.name,
                    detectedObject.extent.x * 100,
                    detectedObject.extent.y * 100,
                    detectedObject.extent.z * 100,
                    detectedObject.isTracked ? "" : "  (tracking paused)"
                ))
                .font(.caption)
                .foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .background(.ultraThinMaterial)
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    private func roomSyncCard(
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

            if syncService.isConnected {
                connectedRoomSyncContent(
                    autoFlushEnabled: autoFlushEnabled,
                    syncService: syncService
                )
            } else {
                Text("Not connected to viewer")
                    .font(.caption)
                    .foregroundStyle(.secondary)

                Button("Connect to viewer") {
                    onConnect()
                }
                .buttonStyle(.borderedProminent)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .background(.ultraThinMaterial)
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    @ViewBuilder
    private func connectedRoomSyncContent(
        autoFlushEnabled: Binding<Bool>,
        syncService: RoomBatchSync
    ) -> some View {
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

            Button("Invoke Beta Estimator") {
                Task {
                    await syncService.invokeBetaValueEstimator()
                }
            }
            .buttonStyle(.bordered)
            .disabled(syncService.isSyncing || syncService.isInvokingBetaCalibration)

            Button("Disconnect", role: .destructive) {
                onDisconnect()
            }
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

        if syncService.isInvokingBetaCalibration {
            Text("Requesting β calibration…")
                .font(.caption)
                .foregroundStyle(.secondary)
        } else if let error = syncService.lastBetaCalibrationError {
            Text("β calibration request failed: \(error)")
                .font(.caption)
                .foregroundStyle(.red)
                .fixedSize(horizontal: false, vertical: true)
        } else if let date = syncService.lastBetaCalibrationRequestDate {
            Text("β calibration requested: \(date.formatted(date: .omitted, time: .standard))")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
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

    private var statusCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Circle()
                    .fill(planeState.floorDetected ? Color.green : Color.orange)
                    .frame(width: 10, height: 10)

                Text(planeState.floorDetected ? "Floor detected" : "Scanning…")
                    .font(.headline)
            }

            Text(planeState.statusText)
                .font(.subheadline)
                .foregroundStyle(.primary)
                .fixedSize(horizontal: false, vertical: true)

            if let floorHeight = planeState.floorHeight {
                Text(String(format: "Plane height: %.2f m", floorHeight))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .background(.ultraThinMaterial)
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    private var playingAreaCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Circle()
                    .fill(playingAreaColor)
                    .frame(width: 10, height: 10)

                Text("Playing area")
                    .font(.headline)
            }

            Text(playingAreaCapture.statusText)
                .font(.subheadline)
                .fixedSize(horizontal: false, vertical: true)

            if playingAreaCapture.state != .idle {
                Text("\(playingAreaCapture.vertices.count) boundary points")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            HStack {
                switch playingAreaCapture.state {
                case .idle:
                    Button("Start") {
                        if let floor = planeState.selectedFloor {
                            playingAreaCapture.start(floor: floor)
                        }
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(!planeState.floorDetected || planeState.selectedFloor == nil)
                case .capturing:
                    Button("Stop") {
                        playingAreaCapture.stop()
                    }
                    .buttonStyle(.borderedProminent)

                    Button("Cancel", role: .destructive) {
                        playingAreaCapture.cancel()
                    }
                    .buttonStyle(.bordered)
                case .completed:
                    Button("Reset") {
                        playingAreaCapture.reset()
                    }
                    .buttonStyle(.bordered)
                }

                Spacer()
            }

            if !planeState.floorDetected && playingAreaCapture.state == .idle {
                Text("A confirmed floor is required before recording.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .background(.ultraThinMaterial)
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    private var playingAreaColor: Color {
        switch playingAreaCapture.state {
        case .idle:
            return planeState.floorDetected ? .gray : .orange
        case .capturing:
            return .red
        case .completed:
            return .mint
        }
    }

    private var planeColorLegend: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Colors")
                .font(.subheadline.weight(.semibold))

            legendRow(color: .orange, label: "Detected object border")
            legendRow(color: .teal, label: "Detected display AprilTag border")
            legendRow(color: .red, label: "Origin +X axis")
            legendRow(color: .green, label: "Origin +Y axis")
            legendRow(color: .blue, label: "Origin +Z axis")

            Text("Plane colors")
                .font(.subheadline.weight(.semibold))
                .padding(.top, 4)

            ForEach(PlaneVisualizationStyle.legendItems, id: \.label) { item in
                legendRow(color: Color(uiColor: item.color), label: item.label)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .background(.ultraThinMaterial)
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
    }

    private func legendRow(color: Color, label: String) -> some View {
        HStack(spacing: 8) {
            Circle()
                .fill(color)
                .frame(width: 10, height: 10)
            Text(label)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    private func featurePointControls(
        showFramePoints: Binding<Bool>,
        showWorldMapPoints: Binding<Bool>
    ) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Sparse feature points")
                .font(.subheadline.weight(.semibold))

            Toggle(isOn: showFramePoints) {
                VStack(alignment: .leading, spacing: 2) {
                    Label("Frame points (blue)", systemImage: "circle.fill")
                        .foregroundStyle(.blue)
                    Text("\(featurePointCloud.framePointCount) points from ARFrame.rawFeaturePoints")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }

            Toggle(isOn: showWorldMapPoints) {
                VStack(alignment: .leading, spacing: 2) {
                    Label("World map points (white)", systemImage: "circle.fill")
                        .foregroundStyle(.secondary)
                    Text("\(featurePointCloud.worldMapPointCount) points from ARWorldMap.rawFeaturePoints")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }

            Text("World map status: \(WorldMappingStatusLabel.displayValue(featurePointCloud.worldMappingStatus))")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .background(.ultraThinMaterial)
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .toggleStyle(.switch)
    }

    private var instructionCard: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("How to scan")
                .font(.subheadline.weight(.semibold))

            Text("1. Point the camera at the external display AprilTag or scanned playground object")
            Text("2. Point the camera at floors and walls")
            Text("3. Move the phone slowly to scan horizontal and vertical surfaces")
            Text("4. Keep the room well lit")
        }
        .font(.caption)
        .foregroundStyle(.secondary)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .background(.ultraThinMaterial)
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
    }

}
