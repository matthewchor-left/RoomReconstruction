//
//  DetectedObjectInfo.swift
//  RoomReconstruction
//

import ARKit
import simd

struct DetectedObjectInfo: Equatable, Identifiable {
    let id: UUID
    let name: String
    let transform: simd_float4x4
    let extent: SIMD3<Float>
    let isTracked: Bool

    var position: SIMD3<Float> {
        simd_make_float3(transform.columns.3)
    }
}

struct ObjectDetectionState: Equatable {
    var statusText: String = "Point camera at the scanned playground object…"
    var isDetected: Bool = false
    var isReferenceObjectLoaded: Bool = false
    var detectedObject: DetectedObjectInfo?

    static let searching = ObjectDetectionState()
}
