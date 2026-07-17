//
//  ARServiceContainer.swift
//  FloorDetection
//

import Observation
import RealityKit

/// Coordinates all AR feature services behind one session.
@Observable
final class ARServiceContainer {

    let planeDetection = PlaneDetectionService()
    let featurePointCloud = FeaturePointCloudService()
    let objectDetection = ObjectDetectionService()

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
            detectionObjects: ObjectDetectionService.referenceObjects()
        )
        sessionService.run(configuration, delegate: delegateMultiplexer)
    }

    func stop() {
        planeDetection.unbind()
        featurePointCloud.unbind()
        objectDetection.unbind()
        delegateMultiplexer.setHandlers([])
        sessionService.pause()
        sessionService.detach()
    }
}
