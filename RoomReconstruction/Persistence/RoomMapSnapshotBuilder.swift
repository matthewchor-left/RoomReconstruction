//
//  RoomMapSnapshotBuilder.swift
//  RoomReconstruction
//

import ARKit

enum RoomMapSnapshotBuilder {

    static func makeState(
        from container: ARServiceContainer,
        worldMap: ARWorldMap,
        trackingState: ARCamera.TrackingState?,
        worldMappingStatus: ARFrame.WorldMappingStatus
    ) -> SavedRoomMapState {
        SavedRoomMapState(
            formatVersion: SavedRoomMapState.currentFormatVersion,
            savedAt: Date().timeIntervalSince1970,
            worldMappingStatus: WorldMappingStatusLabel.protocolValue(worldMappingStatus),
            trackingState: trackingStateLabel(trackingState),
            planes: container.planeDetection.planeSnapshots(),
            worldPoints: DetectionSnapshotBuilder.featurePointSnapshots(from: worldMap.rawFeaturePoints),
            playingArea: container.playingAreaCapture.snapshot,
            playground: DetectionSnapshotBuilder.playgroundSnapshot(from: container.objectDetection.state),
            screen: DetectionSnapshotBuilder.screenSnapshot(from: container.screenDetection.state)
        )
    }

    private static func trackingStateLabel(_ state: ARCamera.TrackingState?) -> String {
        guard let state else { return "unavailable" }
        switch state {
        case .normal:
            return "normal"
        case .notAvailable:
            return "not_available"
        case .limited(let reason):
            switch reason {
            case .initializing:
                return "limited_initializing"
            case .excessiveMotion:
                return "limited_excessive_motion"
            case .insufficientFeatures:
                return "limited_insufficient_features"
            case .relocalizing:
                return "limited_relocalizing"
            @unknown default:
                return "limited_unknown"
            }
        }
    }
}
