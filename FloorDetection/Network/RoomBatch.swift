//
//  RoomBatch.swift
//  FloorDetection
//

import ARKit
import simd

struct RoomBatch: Codable, Equatable {
    let capturedAt: TimeInterval
    let session: SessionSnapshot
    let planes: [PlaneSnapshot]
    let objects: ObjectsSnapshot
    let points: PointsSnapshot
}

struct SessionSnapshot: Codable, Equatable {
    let trackingState: String
    let worldMappingStatus: String
}

struct PlaneSnapshot: Codable, Equatable, Identifiable {
    let id: String
    let alignment: String
    let classification: String
    let position: [Float]
    let extent: PlaneExtentSnapshot
    let isSelectedFloor: Bool
}

struct PlaneExtentSnapshot: Codable, Equatable {
    let width: Float
    let depth: Float
}

struct ObjectsSnapshot: Codable, Equatable {
    let playground: PlaygroundSnapshot
}

struct PlaygroundSnapshot: Codable, Equatable {
    let detected: Bool
    let tracked: Bool?
    let name: String?
    let position: [Float]?
    let extent: [Float]?
    let error: String?
}

struct PointsSnapshot: Codable, Equatable {
    let worldMap: [[Float]]
}

enum RoomBatchBuilder {

    static let worldMapPointCap = 500

    static func make(
        planeAnchors: [ARPlaneAnchor],
        selectedFloorID: UUID?,
        objectState: ObjectDetectionState,
        worldMapPoints: [SIMD3<Float>],
        worldMappingStatus: ARFrame.WorldMappingStatus,
        trackingState: ARCamera.TrackingState?
    ) -> RoomBatch {
        RoomBatch(
            capturedAt: Date().timeIntervalSince1970,
            session: SessionSnapshot(
                trackingState: trackingStateLabel(trackingState),
                worldMappingStatus: worldMappingStatusLabel(worldMappingStatus)
            ),
            planes: planeAnchors.map { plane in
                let position = plane.transform.columns.3
                let extent = plane.planeExtent
                return PlaneSnapshot(
                    id: plane.identifier.uuidString,
                    alignment: alignmentLabel(plane.alignment),
                    classification: PlaneVisualizationStyle.label(for: plane),
                    position: [position.x, position.y, position.z],
                    extent: PlaneExtentSnapshot(width: extent.width, depth: extent.height),
                    isSelectedFloor: plane.identifier == selectedFloorID
                )
            },
            objects: ObjectsSnapshot(
                playground: playgroundSnapshot(from: objectState)
            ),
            points: PointsSnapshot(
                worldMap: worldMapPoints.prefix(worldMapPointCap).map { [$0.x, $0.y, $0.z] }
            )
        )
    }

    private static func playgroundSnapshot(from state: ObjectDetectionState) -> PlaygroundSnapshot {
        guard state.isReferenceObjectLoaded else {
            return PlaygroundSnapshot(
                detected: false,
                tracked: nil,
                name: nil,
                position: nil,
                extent: nil,
                error: "reference_object_not_loaded"
            )
        }

        guard let object = state.detectedObject else {
            return PlaygroundSnapshot(
                detected: false,
                tracked: false,
                name: PlaygroundReferenceObject.resourceName,
                position: nil,
                extent: nil,
                error: nil
            )
        }

        let position = object.position
        return PlaygroundSnapshot(
            detected: true,
            tracked: object.isTracked,
            name: object.name,
            position: [position.x, position.y, position.z],
            extent: [object.extent.x, object.extent.y, object.extent.z],
            error: nil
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

    private static func worldMappingStatusLabel(_ status: ARFrame.WorldMappingStatus) -> String {
        switch status {
        case .notAvailable:
            return "not_available"
        case .limited:
            return "limited"
        case .extending:
            return "extending"
        case .mapped:
            return "mapped"
        @unknown default:
            return "unknown"
        }
    }

    private static func alignmentLabel(_ alignment: ARPlaneAnchor.Alignment) -> String {
        switch alignment {
        case .horizontal:
            return "horizontal"
        case .vertical:
            return "vertical"
        @unknown default:
            return "unknown"
        }
    }
}
