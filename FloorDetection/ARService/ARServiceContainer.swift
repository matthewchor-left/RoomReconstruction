//
//  ARServiceContainer.swift
//  FloorDetection
//

import Observation
import RealityKit

/// Coordinates all AR feature services behind one session.
@Observable
final class ARServiceContainer {

    let floorDetection = FloorDetectionService()
    let featurePointCloud = FeaturePointCloudService()

    private let sessionService = ARSessionService()
    private let delegateMultiplexer = ARSessionDelegateMultiplexer()

    func start(in arView: ARView) {
        sessionService.attach(to: arView)
        guard let session = sessionService.session else { return }

        floorDetection.bind(arView: arView)
        featurePointCloud.bind(arView: arView, session: session)

        delegateMultiplexer.setHandlers([
            floorDetection,
            featurePointCloud
        ])

        let configuration = sessionService.makePlaneDetectionConfiguration(
            detectHorizontal: true,
            detectVertical: true
        )
        sessionService.run(configuration, delegate: delegateMultiplexer)
    }

    func stop() {
        floorDetection.unbind()
        featurePointCloud.unbind()
        sessionService.pause()
        sessionService.detach()
    }
}
