//
//  DetectedImageInfo.swift
//  RoomReconstruction
//

import ARKit
import simd

struct DetectedImageInfo: Equatable, Identifiable {
    let id: UUID
    let name: String
    let transform: simd_float4x4
    /// Width and height in meters (`ARImageAnchor.physicalSize`).
    let physicalSize: SIMD2<Float>
    let isTracked: Bool

    var position: SIMD3<Float> {
        simd_make_float3(transform.columns.3)
    }
}

struct ImageTrackingState: Equatable {
    var statusText: String = "Point camera at the Nex logo image…"
    var isDetected: Bool = false
    var isReferenceImageLoaded: Bool = false
    var referencePhysicalSize: SIMD2<Float>?
    var detectedImage: DetectedImageInfo?

    static let searching = ImageTrackingState()
}
