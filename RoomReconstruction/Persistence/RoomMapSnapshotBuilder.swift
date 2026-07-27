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
            trackingState: TrackingStateLabel.protocolValue(trackingState),
            planes: container.planeDetection.planeSnapshots(),
            worldPoints: DetectionSnapshotBuilder.featurePointSnapshots(from: worldMap.rawFeaturePoints),
            playingArea: container.playingAreaCapture.snapshot,
            playground: DetectionSnapshotBuilder.playgroundSnapshot(from: container.objectDetection.state),
            screen: screenSnapshotForPersistence(from: container)
        )
    }

    private static func screenSnapshotForPersistence(from container: ARServiceContainer) -> ScreenSnapshot {
        DetectionSnapshotBuilder.screenSnapshot(
            confirmedPlane: container.planeDetection.confirmedScreenPlaneInfo(),
            aprilTagState: container.screenDetection.state
        )
    }

}
