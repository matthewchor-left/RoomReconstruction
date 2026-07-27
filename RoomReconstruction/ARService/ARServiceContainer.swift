//
//  ARServiceContainer.swift
//  RoomReconstruction
//

import ARKit
import Observation
import RealityKit

/// Coordinates all AR feature services behind one session.
@MainActor @Observable
final class ARServiceContainer {

    let planeDetection = PlaneDetectionService()
    let playingAreaCapture = PlayingAreaCaptureService()
    let featurePointCloud = FeaturePointCloudService()
    let objectDetection = ObjectDetectionService()
    let screenDetection = ScreenDetectionService()
    let roomBatchSync = RoomBatchSync()
    let pointSyncQueue = PointSyncQueue()
    let planeSyncQueue = PlaneSyncQueue()

    private let sessionService = ARSessionService()
    private let delegateMultiplexer = ARSessionDelegateMultiplexer()
    private let roomMapStore = RoomMapStore()
    private var activeConfiguration: ARWorldTrackingConfiguration?
    private var isSessionPausedForHandoff = false
    private var qrPairingPauseActive = false
    private var backgroundPauseActive = false
    private var syncSessionId = UUID()
    private var syncSequence = 0
    private(set) var pendingBootstrapBatch: RoomBatch?
    private var pendingLoadedState: SavedRoomMapState?
    private var restoredPlaneIDs: [String] = []
    private var restoredPointIDs: [UInt64] = []

    private(set) var isRestoringMap = false
    private(set) var liveMapSyncEnabled = true

    var hasPendingLoadedMapState: Bool {
        pendingLoadedState != nil
    }

    var isScanComplete: Bool {
        ScanReadiness.isScanComplete(
            trackingState: featurePointCloud.trackingState,
            worldMappingStatus: featurePointCloud.worldMappingStatus
        )
    }

    var isTrackingNormal: Bool {
        ScanReadiness.isTrackingNormal(featurePointCloud.trackingState)
    }

    func applyStagePolicy(
        scene: RoomScene,
        setupStage: SetupStage?,
        legacyAprilTagEnabled: Bool = false
    ) {
        var configuration = SetupStagePolicy.configuration(
            scene: scene,
            setupStage: setupStage,
            hasPendingLoadedMapState: hasPendingLoadedMapState
        )
        if legacyAprilTagEnabled {
            configuration = SetupStagePolicyConfiguration(
                allowsPlaneSyncEnqueue: configuration.allowsPlaneSyncEnqueue,
                allowsPointSyncEnqueue: configuration.allowsPointSyncEnqueue,
                liveMapSyncEnabled: configuration.liveMapSyncEnabled,
                aprilTagDetectionEnabled: true,
                screenSelectionFocusEnabled: configuration.screenSelectionFocusEnabled
            )
        }
        planeDetection.allowsLiveSyncEnqueue = configuration.allowsPlaneSyncEnqueue
        featurePointCloud.allowsLiveSyncEnqueue = configuration.allowsPointSyncEnqueue
        liveMapSyncEnabled = configuration.liveMapSyncEnabled
        planeDetection.floorConfirmMode = floorConfirmMode(scene: scene, setupStage: setupStage)
        planeDetection.setScreenSelectionFocusEnabled(configuration.screenSelectionFocusEnabled)
        screenDetection.aprilTagDetectionEnabled = configuration.aprilTagDetectionEnabled
    }

    func applyInvalidatedConfirmationStages(_ stages: Set<SetupStage>) {
        if stages.contains(.floorSelect) {
            planeDetection.clearConfirmedFloor()
        }
        if stages.contains(.screenSelect) {
            planeDetection.clearConfirmedScreen()
        }
        if stages.contains(.playingArea) {
            playingAreaCapture.reset()
        }
    }

    @discardableResult
    func confirmFloorAndSync() -> Bool {
        guard planeDetection.confirmFloor() else { return false }
        Task {
            await roomBatchSync.flush(container: self, force: true)
        }
        return true
    }

    @discardableResult
    func confirmScreenAndSync() -> Bool {
        guard planeDetection.confirmScreen() else { return false }
        Task {
            await roomBatchSync.flush(container: self, force: true)
        }
        return true
    }

    @discardableResult
    func confirmPlayingAreaAndSync() -> Bool {
        guard playingAreaCapture.state == .completed else { return false }
        Task {
            await roomBatchSync.flush(container: self, force: true)
        }
        return true
    }

    private func floorConfirmMode(scene: RoomScene, setupStage: SetupStage?) -> FloorConfirmMode {
        switch scene {
        case .live:
            return .automatic
        case .setup:
            return .explicit
        case .connect, .home:
            return .explicit
        }
    }

    var isARSessionActive: Bool {
        sessionService.session != nil && !isSessionPausedForHandoff
    }

    func start(in arView: ARView) {
        sessionService.attach(to: arView)
        guard let session = sessionService.session else { return }

        syncSessionId = UUID()
        syncSequence = 0
        pendingBootstrapBatch = nil
        pendingLoadedState = nil
        restoredPlaneIDs = []
        restoredPointIDs = []
        liveMapSyncEnabled = true
        featurePointCloud.allowsLiveSyncEnqueue = true
        planeDetection.allowsLiveSyncEnqueue = true
        pointSyncQueue.reset()
        planeSyncQueue.reset()
        featurePointCloud.resetPointSyncState()

        planeDetection.bind(arView: arView, planeSyncQueue: planeSyncQueue)
        playingAreaCapture.bind(arView: arView)
        planeDetection.onSelectedFloorChanged = { [weak playingAreaCapture] floor in
            playingAreaCapture?.reconcileFloor(floor)
        }
        featurePointCloud.bind(arView: arView, session: session, pointSyncQueue: pointSyncQueue)
        objectDetection.bind(arView: arView)
        screenDetection.bind(arView: arView)

        delegateMultiplexer.setHandlers([
            planeDetection,
            playingAreaCapture,
            featurePointCloud,
            objectDetection,
            screenDetection
        ])

        let configuration = sessionService.makePlaneDetectionConfiguration(
            detectHorizontal: true,
            detectVertical: true,
            detectionObjects: objectDetection.detectionObjects,
            detectionImages: screenDetection.detectionImages
        )
        activeConfiguration = configuration
        qrPairingPauseActive = false
        backgroundPauseActive = false
        isSessionPausedForHandoff = false
        sessionService.run(configuration, delegate: delegateMultiplexer)
        roomBatchSync.start(with: self)
    }

    /// Pauses ARKit before the QR pairing UI acquires the camera.
    func beginQRPairingPause() {
        qrPairingPauseActive = true
        pauseSessionIfNeeded()
    }

    /// Resumes ARKit after the QR scanner has fully released the camera.
    @MainActor
    func endQRPairingPause() async {
        guard qrPairingPauseActive else { return }
        qrPairingPauseActive = false
        guard !backgroundPauseActive else { return }
        // AVCaptureSession teardown is complete before this callback, but the
        // capture daemon can release hardware a moment later.
        try? await Task.sleep(for: .milliseconds(250))
        guard !Task.isCancelled else { return }
        resumeSession()
    }

    func beginBackgroundPause() {
        guard !qrPairingPauseActive else { return }
        guard !backgroundPauseActive else { return }
        backgroundPauseActive = true
        pauseSessionIfNeeded()
    }

    @MainActor
    func endBackgroundPause() async {
        guard !qrPairingPauseActive else { return }
        guard backgroundPauseActive else { return }
        backgroundPauseActive = false
        resumeSession()
    }

    func stop() {
        roomBatchSync.stop()
        activeConfiguration = nil
        qrPairingPauseActive = false
        backgroundPauseActive = false
        isSessionPausedForHandoff = false
        pointSyncQueue.reset()
        planeSyncQueue.reset()
        syncSessionId = UUID()
        pendingBootstrapBatch = nil
        pendingLoadedState = nil
        restoredPlaneIDs = []
        restoredPointIDs = []
        planeDetection.onSelectedFloorChanged = nil
        planeDetection.unbind()
        playingAreaCapture.unbind()
        featurePointCloud.unbind()
        objectDetection.unbind()
        screenDetection.unbind()
        delegateMultiplexer.setHandlers([])
        sessionService.detach()
    }

    @MainActor
    func makeRoomBatch() -> RoomBatch {
        let camera = sessionService.session?.currentFrame?.camera
        syncSequence += 1
        return RoomBatchBuilder.make(
            sessionId: syncSessionId,
            sequence: syncSequence,
            pointOps: pointSyncQueue.drain(),
            planeOps: planeSyncQueue.drain(),
            playingArea: playingAreaCapture.snapshot,
            objectState: objectDetection.state,
            screen: screenSnapshotForBatch(),
            framePoints: featurePointCloud.framePointPositions(),
            worldMappingStatus: featurePointCloud.worldMappingStatus,
            trackingState: camera?.trackingState,
            phone: camera.map { DetectionSnapshotBuilder.phoneSnapshot(transform: $0.transform) }
        )
    }

    func isCurrentSession(_ sessionID: String) -> Bool {
        sessionID == syncSessionId.uuidString
    }

    func restorePointOps(_ ops: [PointOp], for sessionID: String) {
        guard isCurrentSession(sessionID) else { return }
        pointSyncQueue.restore(ops)
    }

    func restorePlaneOps(_ ops: [PlaneOp], for sessionID: String) {
        guard isCurrentSession(sessionID) else { return }
        planeSyncQueue.restore(ops)
    }

    @MainActor
    func captureRoomMapSnapshot() async throws -> RoomMapSnapshot {
        guard isARSessionActive, let session = sessionService.session else {
            throw RoomMapSaveError.arSessionUnavailable
        }

        let camera = session.currentFrame?.camera
        guard case .normal = camera?.trackingState,
              featurePointCloud.worldMappingStatus == .mapped
        else {
            throw RoomMapSaveError.trackingNotReady
        }

        let (worldMap, worldMapData) = try await ARWorldMapArchive.capture(from: session)
        let state = RoomMapSnapshotBuilder.makeState(
            from: self,
            worldMap: worldMap,
            trackingState: camera?.trackingState,
            worldMappingStatus: featurePointCloud.worldMappingStatus
        )

        return RoomMapSnapshot(worldMapData: worldMapData, state: state)
    }

    func saveRoomMap(named displayName: String) async throws -> RoomMapManifest {
        let snapshot = try await captureRoomMapSnapshot()
        return try roomMapStore.save(displayName: displayName, snapshot: snapshot)
    }

    func listSavedMaps() throws -> [RoomMapManifest] {
        try roomMapStore.listMaps()
    }

    @MainActor
    func loadRoomMap(id: String) async throws -> RoomMapManifest {
        guard isARSessionActive else {
            throw RoomMapLoadError.arSessionUnavailable
        }

        await roomBatchSync.waitForIdle()
        isRestoringMap = true
        defer { isRestoringMap = false }

        let (manifest, snapshot) = try roomMapStore.load(id: id)
        let worldMap = try ARWorldMapArchive.unarchive(snapshot.worldMapData)

        beginMapRestoreSession()
        pendingLoadedState = snapshot.state
        planeDetection.prepareForMapRestore()

        guard let configuration = activeConfiguration else {
            throw RoomMapLoadError.arSessionUnavailable
        }
        let restoreConfiguration = configuration.copy() as! ARWorldTrackingConfiguration
        restoreConfiguration.initialWorldMap = worldMap
        sessionService.run(
            restoreConfiguration,
            delegate: delegateMultiplexer,
            options: [.resetTracking, .removeExistingAnchors]
        )

        liveMapSyncEnabled = false
        featurePointCloud.allowsLiveSyncEnqueue = false
        planeDetection.allowsLiveSyncEnqueue = false

        return manifest
    }

    func resumeLiveMapSync() {
        if let state = pendingLoadedState {
            pendingLoadedState = nil
            applyLoadedState(state)
            flushDeferredMapBootstrap(state: state)
        }

        liveMapSyncEnabled = true
        featurePointCloud.resumeLiveSync(replacing: restoredPointIDs)
        planeDetection.resumeLiveSync(replacing: restoredPlaneIDs)
        restoredPointIDs = []
        restoredPlaneIDs = []
    }

    private func flushDeferredMapBootstrap(state: SavedRoomMapState) {
        let camera = sessionService.session?.currentFrame?.camera
        let phone = camera.map { DetectionSnapshotBuilder.phoneSnapshot(transform: $0.transform) }
        let batch = RoomMapBootstrapBuilder.make(
            sessionId: syncSessionId,
            state: state,
            phone: phone
        )
        syncSequence = 1
        pendingBootstrapBatch = batch

        guard roomBatchSync.isConnected else { return }
        Task {
            try? await roomBatchSync.flushBootstrap(batch, container: self)
        }
    }

    private func beginMapRestoreSession() {
        syncSessionId = UUID()
        syncSequence = 0
        pointSyncQueue.reset()
        planeSyncQueue.reset()
        featurePointCloud.resetPointSyncState()
        pendingBootstrapBatch = nil
        restoredPointIDs = []
    }

    private func applyLoadedState(_ state: SavedRoomMapState) {
        restoredPlaneIDs = state.planes.map(\.id)
        restoredPointIDs = state.worldPoints.map(\.id)
        planeDetection.prepareForMapRestore()
        playingAreaCapture.applyLoaded(state.playingArea)
        objectDetection.applyLoaded(state.playground)
        screenDetection.applyLoaded(state.screen)
        featurePointCloud.applyLoaded(worldPoints: state.worldPoints)
    }

    func clearPendingBootstrap(matching batch: RoomBatch) {
        guard pendingBootstrapBatch == batch else { return }
        pendingBootstrapBatch = nil
    }

    private func screenSnapshotForBatch() -> ScreenSnapshot {
        DetectionSnapshotBuilder.screenSnapshot(
            confirmedPlane: planeDetection.confirmedScreenPlaneInfo(),
            aprilTagState: screenDetection.state
        )
    }

    private func pauseSessionIfNeeded() {
        guard !isSessionPausedForHandoff else { return }
        sessionService.pause()
        isSessionPausedForHandoff = true
    }

    @MainActor
    private func resumeSession() {
        guard isSessionPausedForHandoff, let configuration = activeConfiguration else { return }
        // Do not retry ARSession.run here. Repeated runs contend with AVCapture
        // during QR handoff and are not a reliable indication of camera readiness.
        sessionService.run(configuration, delegate: delegateMultiplexer, options: [])
        isSessionPausedForHandoff = false
    }
}
