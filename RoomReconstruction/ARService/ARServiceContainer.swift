//
//  ARServiceContainer.swift
//  RoomReconstruction
//

import ARKit
import Observation
import RealityKit

/// Coordinates all AR feature services behind one session.
@Observable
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

    private(set) var isRestoringMap = false
    private(set) var liveMapSyncEnabled = true

    var isARSessionActive: Bool {
        sessionService.session != nil && !isSessionPausedForHandoff
    }

    func start(in arView: ARView) {
        sessionService.attach(to: arView)
        guard let session = sessionService.session else { return }

        syncSessionId = UUID()
        syncSequence = 0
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
        await resumeSessionWithRetry()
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
        await resumeSessionWithRetry()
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
            screenState: screenDetection.state,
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
        guard case .normal = camera?.trackingState else {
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

        isRestoringMap = true
        defer { isRestoringMap = false }

        let (manifest, snapshot) = try roomMapStore.load(id: id)
        let worldMap = try ARWorldMapArchive.unarchive(snapshot.worldMapData)

        beginMapRestoreSession()
        applyLoadedState(snapshot.state)

        guard var configuration = activeConfiguration else {
            throw RoomMapLoadError.arSessionUnavailable
        }
        configuration.initialWorldMap = worldMap
        activeConfiguration = configuration
        sessionService.run(configuration, delegate: delegateMultiplexer, options: [])

        liveMapSyncEnabled = false
        featurePointCloud.allowsLiveSyncEnqueue = false
        planeDetection.allowsLiveSyncEnqueue = false

        let camera = sessionService.session?.currentFrame?.camera
        let batch = RoomMapBootstrapBuilder.make(
            sessionId: syncSessionId,
            state: snapshot.state,
            phone: camera.map { DetectionSnapshotBuilder.phoneSnapshot(transform: $0.transform) }
        )
        syncSequence = 1

        if roomBatchSync.isConnected {
            try await roomBatchSync.flushBootstrap(batch, container: self)
        }

        return manifest
    }

    func resumeLiveMapSync() {
        liveMapSyncEnabled = true
        featurePointCloud.allowsLiveSyncEnqueue = true
        planeDetection.allowsLiveSyncEnqueue = true
    }

    private func beginMapRestoreSession() {
        syncSessionId = UUID()
        syncSequence = 0
        pointSyncQueue.reset()
        planeSyncQueue.reset()
        featurePointCloud.resetPointSyncState()
    }

    private func applyLoadedState(_ state: SavedRoomMapState) {
        planeDetection.prepareForMapRestore()
        playingAreaCapture.applyLoaded(state.playingArea)
        objectDetection.applyLoaded(state.playground)
        screenDetection.applyLoaded(state.screen)
        featurePointCloud.applyLoaded(worldPoints: state.worldPoints)
    }

    private func pauseSessionIfNeeded() {
        guard !isSessionPausedForHandoff else { return }
        if let arView = sessionService.arView {
            arView.session.pause()
        } else {
            sessionService.pause()
        }
        isSessionPausedForHandoff = true
    }

    @MainActor
    private func resumeSessionWithRetry() async {
        guard isSessionPausedForHandoff, let configuration = activeConfiguration else { return }

        for attempt in 0..<10 {
            sessionService.run(configuration, delegate: delegateMultiplexer, options: [])

            let delayMs = 200 + attempt * 75
            try? await Task.sleep(for: .milliseconds(delayMs))

            if sessionService.session?.currentFrame != nil {
                isSessionPausedForHandoff = false
                return
            }

            sessionService.pause()
        }

        sessionService.run(configuration, delegate: delegateMultiplexer, options: [])
        isSessionPausedForHandoff = false
    }
}
