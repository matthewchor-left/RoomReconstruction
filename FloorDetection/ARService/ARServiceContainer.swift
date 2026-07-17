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
    let imageDetection = ImageDetectionService()

    private let sessionService = ARSessionService()
    private let delegateMultiplexer = ARSessionDelegateMultiplexer()

    func start(in arView: ARView) {
        sessionService.attach(to: arView)
        guard let session = sessionService.session else { return }

        planeDetection.bind(arView: arView)
        featurePointCloud.bind(arView: arView, session: session)
        imageDetection.bind(arView: arView)

        delegateMultiplexer.setHandlers([
            planeDetection,
            featurePointCloud,
            imageDetection
        ])

        let configuration = sessionService.makePlaneDetectionConfiguration(
            detectHorizontal: true,
            detectVertical: true,
            detectionImages: ImageDetectionService.referenceImages()
        )
        sessionService.run(configuration, delegate: delegateMultiplexer)
    }

    func stop() {
        planeDetection.unbind()
        featurePointCloud.unbind()
        imageDetection.unbind()
        delegateMultiplexer.setHandlers([])
        sessionService.pause()
        sessionService.detach()
    }
}
