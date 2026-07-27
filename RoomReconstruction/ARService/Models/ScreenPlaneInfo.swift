//
//  ScreenPlaneInfo.swift
//  RoomReconstruction
//

import ARKit
import simd

/// Snapshot of a vertical plane selected as the confirmed screen.
struct ScreenPlaneInfo: Equatable, Identifiable {
    let id: UUID
    let transform: simd_float4x4
    let width: Float
    let height: Float
    let classificationLabel: String
}
