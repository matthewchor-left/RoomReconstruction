//
//  ARServiceContainer.swift
//  FloorDetection
//

import ARKit
import Observation
import RealityKit

/// Coordinates all AR feature services behind one session.
@Observable
final class ARServiceContainer {

    let planeDetection = PlaneDetectionService()
    let featurePointCloud = FeaturePointCloudService()
    let objectDetection = ObjectDetectionService()
    let roomBatchSync = RoomBatchSync()

    private let sessionService = ARSessionService()
    private let delegateMultiplexer = ARSessionDelegateMultiplexer()

    func start(in arView: ARView) {
        sessionService.attach(to: arView)
        guard let session = sessionService.session else { return }

        planeDetection.bind(arView: arView)
        featurePointCloud.bind(arView: arView, session: session)
        objectDetection.bind(arView: arView)

        delegateMultiplexer.setHandlers([
            planeDetection,
            featurePointCloud,
            objectDetection
        ])

        let configuration = sessionService.makePlaneDetectionConfiguration(
            detectHorizontal: true,
            detectVertical: true,
            detectionObjects: objectDetection.detectionObjects
        )
        sessionService.run(configuration, delegate: delegateMultiplexer)
        roomBatchSync.start(with: self)
    }

    func stop() {
        roomBatchSync.stop()
        planeDetection.unbind()
        featurePointCloud.unbind()
        objectDetection.unbind()
        delegateMultiplexer.setHandlers([])
        sessionService.pause()
        sessionService.detach()
    }

    func makeRoomBatch() -> RoomBatch {
        let trackingState = sessionService.session?.currentFrame?.camera.trackingState
        return RoomBatchBuilder.make(
            planeAnchors: planeDetection.allPlaneAnchors(),
            selectedFloorID: planeDetection.selectedFloorAnchorID,
            objectState: objectDetection.state,
            worldMapPoints: featurePointCloud.worldMapPointPositions(),
            worldMappingStatus: featurePointCloud.worldMappingStatus,
            trackingState: trackingState
        )
    }
}
