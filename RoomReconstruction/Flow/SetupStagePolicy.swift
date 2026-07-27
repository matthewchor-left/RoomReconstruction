//
//  SetupStagePolicy.swift
//  RoomReconstruction
//

import ARKit

struct SetupStagePolicyConfiguration: Equatable {
    let allowsPlaneSyncEnqueue: Bool
    let allowsPointSyncEnqueue: Bool
    let liveMapSyncEnabled: Bool
}

enum ScanReadiness {

    static func isScanComplete(
        trackingState: ARCamera.TrackingState?,
        worldMappingStatus: ARFrame.WorldMappingStatus
    ) -> Bool {
        isTrackingNormal(trackingState) && worldMappingStatus == .mapped
    }

    static func isTrackingNormal(_ trackingState: ARCamera.TrackingState?) -> Bool {
        guard case .normal = trackingState else { return false }
        return true
    }
}

enum SetupStagePolicy {

    static func configuration(
        scene: RoomScene,
        setupStage: SetupStage?,
        hasPendingLoadedMapState: Bool
    ) -> SetupStagePolicyConfiguration {
        switch scene {
        case .connect, .home:
            return SetupStagePolicyConfiguration(
                allowsPlaneSyncEnqueue: false,
                allowsPointSyncEnqueue: false,
                liveMapSyncEnabled: false
            )
        case .live:
            return SetupStagePolicyConfiguration(
                allowsPlaneSyncEnqueue: true,
                allowsPointSyncEnqueue: true,
                liveMapSyncEnabled: true
            )
        case .setup:
            guard let setupStage else {
                return SetupStagePolicyConfiguration(
                    allowsPlaneSyncEnqueue: false,
                    allowsPointSyncEnqueue: false,
                    liveMapSyncEnabled: false
                )
            }

            switch setupStage {
            case .scanning:
                return SetupStagePolicyConfiguration(
                    allowsPlaneSyncEnqueue: true,
                    allowsPointSyncEnqueue: true,
                    liveMapSyncEnabled: true
                )
            case .relocalizing:
                return SetupStagePolicyConfiguration(
                    allowsPlaneSyncEnqueue: false,
                    allowsPointSyncEnqueue: false,
                    liveMapSyncEnabled: false
                )
            case .floorSelect:
                return SetupStagePolicyConfiguration(
                    allowsPlaneSyncEnqueue: false,
                    allowsPointSyncEnqueue: !hasPendingLoadedMapState,
                    liveMapSyncEnabled: !hasPendingLoadedMapState
                )
            case .screenSelect, .playingArea:
                if hasPendingLoadedMapState {
                    return SetupStagePolicyConfiguration(
                        allowsPlaneSyncEnqueue: true,
                        allowsPointSyncEnqueue: true,
                        liveMapSyncEnabled: false
                    )
                }
                return SetupStagePolicyConfiguration(
                    allowsPlaneSyncEnqueue: true,
                    allowsPointSyncEnqueue: true,
                    liveMapSyncEnabled: true
                )
            }
        }
    }
}
