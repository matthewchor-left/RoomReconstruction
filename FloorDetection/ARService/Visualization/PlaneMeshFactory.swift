//
//  PlaneMeshFactory.swift
//  FloorDetection
//

import ARKit
import RealityKit

/// Builds RealityKit meshes from ARKit plane geometry.
enum PlaneMeshFactory {

    struct MeshResult {
        let mesh: MeshResource
        let usesGeometry: Bool
    }

    /// Convex mesh from `ARPlaneAnchor.geometry` in the anchor's local space.
    static func mesh(from geometry: ARPlaneGeometry) -> MeshResource? {
        let positions = geometry.vertices.map { SIMD3<Float>($0) }
        guard positions.count >= 3 else { return nil }

        let indices = geometry.triangleIndices.map { UInt32($0) }
        guard indices.count >= 3 else { return nil }

        var descriptor = MeshDescriptor(name: "ARPlaneGeometry")
        descriptor.positions = MeshBuffers.Positions(positions)
        descriptor.primitives = .triangles(indices)

        return try? MeshResource.generate(from: [descriptor])
    }

    /// Geometry mesh when possible; rectangular fallback for early/incomplete detections.
    static func meshResult(from anchor: ARPlaneAnchor) -> MeshResult? {
        if let geometryMesh = mesh(from: anchor.geometry) {
            return MeshResult(mesh: geometryMesh, usesGeometry: true)
        }

        let extent = anchor.planeExtent
        let width = max(extent.width, 0.05)
        let depth = max(extent.height, 0.05)
        let fallbackMesh = MeshResource.generatePlane(width: width, depth: depth)
        return MeshResult(mesh: fallbackMesh, usesGeometry: false)
    }
}
