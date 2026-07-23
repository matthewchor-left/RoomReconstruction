//
//  ScreenDetectionState.swift
//  RoomReconstruction
//

import ARKit
import simd

struct DetectedScreenInfo: Equatable, Identifiable {
    let id: UUID
    let transform: simd_float4x4
    /// Display width and height in meters.
    let displaySize: SIMD2<Float>
    let isTracked: Bool
    let scaleEstimate: DisplayScaleEstimate

    var position: SIMD3<Float> {
        simd_make_float3(transform.columns.3)
    }
}

struct ScreenDetectionState: Equatable {
    var statusText: String = "Point camera at the external display AprilTag"
    var isDetected: Bool = false
    var isReferenceImageLoaded: Bool = false
    var seedPhysicalWidth: Float?
    var detectedScreen: DetectedScreenInfo?
    var isHeld: Bool = false

    static let searching = ScreenDetectionState()
}
