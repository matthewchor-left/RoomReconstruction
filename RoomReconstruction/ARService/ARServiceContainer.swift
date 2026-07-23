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
    let imageTracking = ImageTrackingService()
    let roomBatchSync = RoomBatchSync()
    let pointSyncQueue = PointSyncQueue()
    let planeSyncQueue = PlaneSyncQueue()

    private let sessionService = ARSessionService()
    private let delegateMultiplexer = ARSessionDelegateMultiplexer()
    private var activeConfiguration: ARWorldTrackingConfiguration?
    private var isSessionPausedForHandoff = false
    private var syncSessionId = UUID()
    private var syncSequence = 0

    func start(in arView: ARView) {
        sessionService.attach(to: arView)
        guard let session = sessionService.session else { return }

        syncSessionId = UUID()
        syncSequence = 0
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
        imageTracking.bind(arView: arView)

        delegateMultiplexer.setHandlers([
            planeDetection,
            playingAreaCapture,
            featurePointCloud,
            objectDetection,
            imageTracking
        ])

        let configuration = sessionService.makePlaneDetectionConfiguration(
            detectHorizontal: true,
            detectVertical: true,
            detectionObjects: objectDetection.detectionObjects,
            detectionImages: imageTracking.detectionImages
        )
        activeConfiguration = configuration
        isSessionPausedForHandoff = false
        sessionService.run(configuration, delegate: delegateMultiplexer)
        roomBatchSync.start(with: self)
    }

    /// Pauses ARKit while another capture session (e.g. QR scanner) uses the camera.
    func pauseForExternalCamera() {
        guard !isSessionPausedForHandoff else { return }
        sessionService.pause()
        isSessionPausedForHandoff = true
    }

    /// Resumes the existing AR session without resetting tracking or sync state.
    func resumeAfterExternalCamera() {
        guard isSessionPausedForHandoff, let configuration = activeConfiguration else { return }
        sessionService.run(configuration, delegate: delegateMultiplexer, options: [])
        isSessionPausedForHandoff = false
    }

    func stop() {
        roomBatchSync.stop()
        activeConfiguration = nil
        isSessionPausedForHandoff = false
        pointSyncQueue.reset()
        planeSyncQueue.reset()
        syncSessionId = UUID()
        planeDetection.onSelectedFloorChanged = nil
        planeDetection.unbind()
        playingAreaCapture.unbind()
        featurePointCloud.unbind()
        objectDetection.unbind()
        imageTracking.unbind()
        delegateMultiplexer.setHandlers([])
        sessionService.detach()
    }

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
            framePoints: featurePointCloud.framePointPositions(),
            worldMappingStatus: featurePointCloud.worldMappingStatus,
            trackingState: camera?.trackingState,
            camera: camera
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
}
