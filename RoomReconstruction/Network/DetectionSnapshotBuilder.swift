//
//  DetectionSnapshotBuilder.swift
//  RoomReconstruction
//

import ARKit
import simd

enum DetectionSnapshotBuilder {

    static func screenSnapshot(from state: ScreenDetectionState) -> ScreenSnapshot {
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

    static func screenSnapshot(from plane: ScreenPlaneInfo) -> ScreenSnapshot {
        ScreenSnapshot(
            detected: true,
            tracked: true,
            held: nil,
            transform: matrixArray(plane.transform),
            width: plane.width,
            height: plane.height,
            error: nil
        )
    }

    static func screenSnapshot(
        confirmedPlane: ScreenPlaneInfo?,
        aprilTagState: ScreenDetectionState
    ) -> ScreenSnapshot {
        if let confirmedPlane {
            return screenSnapshot(from: confirmedPlane)
        }
        return screenSnapshot(from: aprilTagState)
    }

    static func playgroundSnapshot(from state: ObjectDetectionState) -> PlaygroundSnapshot {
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

    static func featurePointSnapshots(from pointCloud: ARPointCloud?) -> [FeaturePointSnapshot] {
        guard let pointCloud else { return [] }

        let identifiers = pointCloud.identifiers
        let positions = pointCloud.points
        var snapshots: [FeaturePointSnapshot] = []
        snapshots.reserveCapacity(min(identifiers.count, positions.count))

        for index in 0 ..< min(identifiers.count, positions.count) {
            let position = positions[index]
            snapshots.append(FeaturePointSnapshot(
                id: identifiers[index],
                position: [position.x, position.y, position.z]
            ))
        }

        return snapshots
    }

    static func phoneSnapshot(transform: simd_float4x4) -> PhoneSnapshot {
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

    static func matrixArray(_ matrix: simd_float4x4) -> [Float] {
        [
            matrix.columns.0.x, matrix.columns.0.y, matrix.columns.0.z, matrix.columns.0.w,
            matrix.columns.1.x, matrix.columns.1.y, matrix.columns.1.z, matrix.columns.1.w,
            matrix.columns.2.x, matrix.columns.2.y, matrix.columns.2.z, matrix.columns.2.w,
            matrix.columns.3.x, matrix.columns.3.y, matrix.columns.3.z, matrix.columns.3.w
        ]
    }

    static func matrix(from array: [Float]) -> simd_float4x4? {
        guard array.count == 16 else { return nil }
        return simd_float4x4(
            columns: (
                SIMD4(array[0], array[1], array[2], array[3]),
                SIMD4(array[4], array[5], array[6], array[7]),
                SIMD4(array[8], array[9], array[10], array[11]),
                SIMD4(array[12], array[13], array[14], array[15])
            )
        )
    }
}
