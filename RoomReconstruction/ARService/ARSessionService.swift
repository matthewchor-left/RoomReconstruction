//
//  ARSessionService.swift
//  RoomReconstruction
//
//  Shared ARKit session lifecycle and configuration.
//

import ARKit
import RealityKit

/// Manages the underlying `ARSession` used by AR features in this app.
final class ARSessionService {

    private(set) weak var arView: ARView?
    private(set) var session: ARSession?

    // MARK: - Setup

    func attach(to arView: ARView) {
        arView.automaticallyConfigureSession = false
        // Unlit wireframes don't need env probes; avoids probe-consumer warnings on session reset.
        arView.renderOptions.insert(.disableAREnvironmentLighting)
        self.arView = arView
        session = arView.session
    }

    func detach() {
        session?.pause()
        session = nil
        arView = nil
    }

    // MARK: - Session control

    func run(
        _ configuration: ARWorldTrackingConfiguration,
        delegate: ARSessionDelegate,
        options: ARSession.RunOptions = [.resetTracking, .removeExistingAnchors]
    ) {
        guard let session else { return }
        session.delegate = delegate
        session.run(configuration, options: options)
    }

    func pause() {
        session?.pause()
    }

    // MARK: - Configurations

    /// Base world-tracking configuration shared by AR features.
    func makeWorldTrackingConfiguration() -> ARWorldTrackingConfiguration {
        let configuration = ARWorldTrackingConfiguration()
        configuration.worldAlignment = .gravity
        configuration.environmentTexturing = .none
        return configuration
    }

    /// Configuration for horizontal plane detection (floors, tables).
    func makePlaneDetectionConfiguration(
        detectHorizontal: Bool = true,
        detectVertical: Bool = false,
        detectionObjects: Set<ARReferenceObject> = [],
        detectionImages: Set<ARReferenceImage> = []
    ) -> ARWorldTrackingConfiguration {
        let configuration = makeWorldTrackingConfiguration()

        var planeDetection: ARWorldTrackingConfiguration.PlaneDetection = []
        if detectHorizontal { planeDetection.insert(.horizontal) }
        if detectVertical { planeDetection.insert(.vertical) }

        configuration.planeDetection = planeDetection

        if !detectionObjects.isEmpty {
            configuration.detectionObjects = detectionObjects
        }

        if !detectionImages.isEmpty {
            configuration.detectionImages = detectionImages
            configuration.automaticImageScaleEstimationEnabled = true
        }

        return configuration
    }
}
