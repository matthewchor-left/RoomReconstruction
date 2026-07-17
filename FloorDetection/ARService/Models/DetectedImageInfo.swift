//
//  DetectedImageInfo.swift
//  FloorDetection
//

import ARKit
import simd

struct DetectedImageInfo: Equatable, Identifiable {
    let id: UUID
    let name: String
    let transform: simd_float4x4
    let width: Float
    let height: Float
    let isTracked: Bool

    var position: SIMD3<Float> {
        simd_make_float3(transform.columns.3)
    }
}

struct ImageDetectionState: Equatable {
    var statusText: String = "Point camera at the playground marker…"
    var isDetected: Bool = false
    var isReferenceImageLoaded: Bool = false
    var detectedImage: DetectedImageInfo?

    static let searching = ImageDetectionState()
}
