//
//  FloorPlaneInfo.swift
//  RoomReconstruction
//

import ARKit
import simd

/// Snapshot of the currently selected floor plane.
struct FloorPlaneInfo: Equatable, Identifiable {
    let id: UUID
    let transform: simd_float4x4
    let width: Float
    let depth: Float
    let height: Float
    let classificationLabel: String

    var position: SIMD3<Float> {
        simd_make_float3(transform.columns.3)
    }
}

/// UI-facing state published by `PlaneDetectionService`.
struct PlaneDetectionState: Equatable {
    var statusText: String = "Move phone slowly to scan floors and walls…"
    var floorDetected: Bool = false
    var floorHeight: Float?
    var selectedFloor: FloorPlaneInfo?

    static let scanning = PlaneDetectionState()
}
