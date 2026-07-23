//
//  RoomBatch.swift
//  RoomReconstruction
//

import ARKit
import simd

struct RoomBatch: Codable, Equatable {
    let protocolVersion: Int
    let capturedAt: TimeInterval
    let sessionId: String
    let sequence: Int
    let session: SessionSnapshot
    /// Current iPhone pose in ARKit world coordinates, if an AR frame is available.
    let phone: PhoneSnapshot?
    let framePoints: [[Float]]
    let planeOps: [PlaneOp]
    let playingArea: PlayingAreaSnapshot
    let objects: ObjectsSnapshot
    let pointOps: [PointOp]
}

struct SessionSnapshot: Codable, Equatable {
    let trackingState: String
    let worldMappingStatus: String
}

struct PhoneSnapshot: Codable, Equatable {
    /// Camera origin in ARKit world coordinates, in meters.
    let position: [Float]
    /// Camera orientation in ARKit world coordinates as `[x, y, z, w]`.
    let orientation: [Float]
    /// Column-major 4×4 camera-to-world transform.
    let transform: [Float]
}

struct PlayingAreaSnapshot: Codable, Equatable {
    let state: PlayingAreaCaptureState
    let floorPlaneID: String?
    let vertices: [[Float]]
    let center: [Float]?
}

struct PointOp: Codable, Equatable {
    let kind: String
    let points: [FeaturePointSnapshot]?
    let ids: [UInt64]?

    static func add(_ points: [FeaturePointSnapshot]) -> PointOp {
        PointOp(kind: "addPoints", points: points, ids: nil)
    }

    static func remove(_ ids: [UInt64]) -> PointOp {
        PointOp(kind: "removePoints", points: nil, ids: ids)
    }
}

struct FeaturePointSnapshot: Codable, Equatable {
    let id: UInt64
    let position: [Float]
}

struct RoomBatchSyncLog: Equatable {
    let sequence: Int
    let sessionId: String
    let trackingState: String
    let worldMappingStatus: String
    let pointOpCount: Int
    let addPointCount: Int
    let removePointCount: Int
    let framePointCount: Int
    let planeOpCount: Int
    let planeUpsertCount: Int
    let planeRemoveCount: Int
    let playingAreaState: PlayingAreaCaptureState
    let playingAreaVertexCount: Int
    let playgroundDetected: Bool
    let totalSentWorldPointCount: Int

    static func make(from batch: RoomBatch, totalSentWorldPointCount: Int) -> RoomBatchSyncLog {
        var addPointCount = 0
        var removePointCount = 0
        var planeUpsertCount = 0
        var planeRemoveCount = 0
        for op in batch.pointOps {
            switch op.kind {
            case "addPoints":
                addPointCount += op.points?.count ?? 0
            case "removePoints":
                removePointCount += op.ids?.count ?? 0
            default:
                break
            }
        }
        for op in batch.planeOps {
            switch op.kind {
            case "upsertPlanes":
                planeUpsertCount += op.planes?.count ?? 0
            case "removePlanes":
                planeRemoveCount += op.ids?.count ?? 0
            default:
                break
            }
        }

        return RoomBatchSyncLog(
            sequence: batch.sequence,
            sessionId: batch.sessionId,
            trackingState: batch.session.trackingState,
            worldMappingStatus: batch.session.worldMappingStatus,
            pointOpCount: batch.pointOps.count,
            addPointCount: addPointCount,
            removePointCount: removePointCount,
            framePointCount: batch.framePoints.count,
            planeOpCount: batch.planeOps.count,
            planeUpsertCount: planeUpsertCount,
            planeRemoveCount: planeRemoveCount,
            playingAreaState: batch.playingArea.state,
            playingAreaVertexCount: batch.playingArea.vertices.count,
            playgroundDetected: batch.objects.playground.detected,
            totalSentWorldPointCount: totalSentWorldPointCount
        )
    }

    var logLine: String {
        "v=\(RoomBatchBuilder.protocolVersion) seq=\(sequence) session=\(sessionId) "
            + "tracking=\(trackingState) mapping=\(worldMappingStatus) "
            + "pointOps=\(pointOpCount) +\(addPointCount)/-\(removePointCount) "
            + "framePoints=\(framePointCount) planeOps=\(planeOpCount) +\(planeUpsertCount)/-\(planeRemoveCount) "
            + "playingArea=\(playingAreaState.rawValue):\(playingAreaVertexCount) "
            + "totalSentWorldPoints=\(totalSentWorldPointCount) "
            + "playground_detected=\(playgroundDetected)"
    }
}

struct PlaneSnapshot: Codable, Equatable, Identifiable {
    let id: String
    let alignment: String
    let classification: String
    let position: [Float]
    let center: [Float]
    let rotationOnYAxis: Float
    /// Column-major 4×4 anchor transform (matches simd_float4x4 / RealityKit).
    let transform: [Float]
    let extent: PlaneExtentSnapshot
    /// `ARPlaneAnchor.geometry` mesh in anchor-local space (when available).
    let geometry: PlaneGeometrySnapshot?
    let isSelectedFloor: Bool

    static func make(from plane: ARPlaneAnchor, isSelectedFloor: Bool) -> PlaneSnapshot {
        let position = plane.transform.columns.3
        let extent = plane.planeExtent
        let center = plane.center
        return PlaneSnapshot(
            id: plane.identifier.uuidString,
            alignment: alignmentLabel(plane.alignment),
            classification: PlaneVisualizationStyle.label(for: plane),
            position: [position.x, position.y, position.z],
            center: [center.x, center.y, center.z],
            rotationOnYAxis: extent.rotationOnYAxis,
            transform: matrixArray(plane.transform),
            extent: PlaneExtentSnapshot(width: extent.width, depth: extent.height),
            geometry: geometrySnapshot(from: plane),
            isSelectedFloor: isSelectedFloor
        )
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

    private static func matrixArray(_ matrix: simd_float4x4) -> [Float] {
        [
            matrix.columns.0.x, matrix.columns.0.y, matrix.columns.0.z, matrix.columns.0.w,
            matrix.columns.1.x, matrix.columns.1.y, matrix.columns.1.z, matrix.columns.1.w,
            matrix.columns.2.x, matrix.columns.2.y, matrix.columns.2.z, matrix.columns.2.w,
            matrix.columns.3.x, matrix.columns.3.y, matrix.columns.3.z, matrix.columns.3.w
        ]
    }

    private static func geometrySnapshot(from plane: ARPlaneAnchor) -> PlaneGeometrySnapshot? {
        let geometry = plane.geometry
        guard geometry.vertices.count >= 3, geometry.triangleIndices.count >= 3 else {
            return nil
        }

        return PlaneGeometrySnapshot(
            vertices: geometry.vertices.map { vertex in
                [vertex.x, vertex.y, vertex.z]
            },
            triangleIndices: geometry.triangleIndices.map { Int($0) }
        )
    }
}

struct PlaneGeometrySnapshot: Codable, Equatable {
    let vertices: [[Float]]
    let triangleIndices: [Int]
}

struct PlaneOp: Codable, Equatable {
    let kind: String
    let planes: [PlaneSnapshot]?
    let ids: [String]?

    static func upsert(_ planes: [PlaneSnapshot]) -> PlaneOp {
        PlaneOp(kind: "upsertPlanes", planes: planes, ids: nil)
    }

    static func remove(_ ids: [String]) -> PlaneOp {
        PlaneOp(kind: "removePlanes", planes: nil, ids: ids)
    }
}

struct PlaneExtentSnapshot: Codable, Equatable {
    let width: Float
    let depth: Float
}

struct ObjectsSnapshot: Codable, Equatable {
    let playground: PlaygroundSnapshot
    let screen: ScreenSnapshot
}

struct ScreenSnapshot: Codable, Equatable {
    let detected: Bool
    let tracked: Bool?
    let held: Bool?
    let transform: [Float]?
    let width: Float?
    let height: Float?
    let error: String?
}

struct PlaygroundSnapshot: Codable, Equatable {
    let detected: Bool
    let tracked: Bool?
    let name: String?
    /// Anchor origin in world space (translation column of `transform` when detected).
    let position: [Float]?
    /// Column-major 4×4 anchor transform in world space (when detected).
    let transform: [Float]?
    /// Reference-object bounding-box center in anchor-local space.
    let center: [Float]?
    let extent: [Float]?
    let error: String?
}

enum RoomBatchBuilder {

    static let protocolVersion = 4

    static func make(
        sessionId: UUID,
        sequence: Int,
        pointOps: [PointOp],
        planeOps: [PlaneOp],
        playingArea: PlayingAreaSnapshot,
        objectState: ObjectDetectionState,
        screenState: ScreenDetectionState,
        framePoints: [SIMD3<Float>],
        worldMappingStatus: ARFrame.WorldMappingStatus,
        trackingState: ARCamera.TrackingState?,
        camera: ARCamera?
    ) -> RoomBatch {
        RoomBatch(
            protocolVersion: protocolVersion,
            capturedAt: Date().timeIntervalSince1970,
            sessionId: sessionId.uuidString,
            sequence: sequence,
            session: SessionSnapshot(
                trackingState: trackingStateLabel(trackingState),
                worldMappingStatus: worldMappingStatusLabel(worldMappingStatus)
            ),
            phone: camera.map(phoneSnapshot(from:)),
            framePoints: framePoints.map { [$0.x, $0.y, $0.z] },
            planeOps: planeOps,
            playingArea: playingArea,
            objects: ObjectsSnapshot(
                playground: playgroundSnapshot(from: objectState),
                screen: screenSnapshot(from: screenState)
            ),
            pointOps: pointOps
        )
    }

    private static func screenSnapshot(from state: ScreenDetectionState) -> ScreenSnapshot {
        guard state.isReferenceImageLoaded else {
            return ScreenSnapshot(
                detected: false,
                tracked: nil,
                held: nil,
                transform: nil,
                width: nil,
                height: nil,
                error: "reference_image_not_loaded"
            )
        }

        guard let screen = state.detectedScreen else {
            return ScreenSnapshot(
                detected: false,
                tracked: false,
                held: state.isHeld ? true : nil,
                transform: nil,
                width: nil,
                height: nil,
                error: nil
            )
        }

        return ScreenSnapshot(
            detected: true,
            tracked: screen.isTracked,
            held: state.isHeld ? true : nil,
            transform: matrixArray(screen.transform),
            width: screen.displaySize.x,
            height: screen.displaySize.y,
            error: nil
        )
    }

    private static func playgroundSnapshot(from state: ObjectDetectionState) -> PlaygroundSnapshot {
        guard state.isReferenceObjectLoaded else {
            return PlaygroundSnapshot(
                detected: false,
                tracked: nil,
                name: nil,
                position: nil,
                transform: nil,
                center: nil,
                extent: nil,
                error: "reference_object_not_loaded"
            )
        }

        let model = state.referenceModel

        guard let object = state.detectedObject else {
            return PlaygroundSnapshot(
                detected: false,
                tracked: false,
                name: model?.name ?? PlaygroundReferenceObject.resourceName,
                position: nil,
                transform: nil,
                center: model.map { [$0.center.x, $0.center.y, $0.center.z] },
                extent: model.map { [$0.extent.x, $0.extent.y, $0.extent.z] },
                error: nil
            )
        }

        let position = object.position
        return PlaygroundSnapshot(
            detected: true,
            tracked: object.isTracked,
            name: object.name,
            position: [position.x, position.y, position.z],
            transform: matrixArray(object.transform),
            center: [object.center.x, object.center.y, object.center.z],
            extent: [object.extent.x, object.extent.y, object.extent.z],
            error: nil
        )
    }

    private static func phoneSnapshot(from camera: ARCamera) -> PhoneSnapshot {
        let transform = camera.transform
        let position = transform.columns.3
        let rotation = simd_float3x3(columns: (
            SIMD3(transform.columns.0.x, transform.columns.0.y, transform.columns.0.z),
            SIMD3(transform.columns.1.x, transform.columns.1.y, transform.columns.1.z),
            SIMD3(transform.columns.2.x, transform.columns.2.y, transform.columns.2.z)
        ))
        let orientation = simd_quatf(rotation).vector

        return PhoneSnapshot(
            position: [position.x, position.y, position.z],
            orientation: [orientation.x, orientation.y, orientation.z, orientation.w],
            transform: matrixArray(transform)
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
        WorldMappingStatusLabel.protocolValue(status)
    }

    private static func matrixArray(_ matrix: simd_float4x4) -> [Float] {
        [
            matrix.columns.0.x, matrix.columns.0.y, matrix.columns.0.z, matrix.columns.0.w,
            matrix.columns.1.x, matrix.columns.1.y, matrix.columns.1.z, matrix.columns.1.w,
            matrix.columns.2.x, matrix.columns.2.y, matrix.columns.2.z, matrix.columns.2.w,
            matrix.columns.3.x, matrix.columns.3.y, matrix.columns.3.z, matrix.columns.3.w
        ]
    }

}
