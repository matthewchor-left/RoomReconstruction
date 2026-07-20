//
//  PlaneMeshFactory.swift
//  RoomReconstruction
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

    struct ModelPlacement {
        let position: SIMD3<Float>
        let orientation: simd_quatf
    }

    /// Local-space placement for the plane model relative to its `ARPlaneAnchor`.
    ///
    /// Matches Apple's iOS 16+ guidance: the anchor transform is no longer rotated on the Y axis,
    /// so apps must apply `planeExtent.rotationOnYAxis` and `center` to the visual. Horizontal vs
    /// vertical orientation comes from the anchor transform — not different local tilts.
    static func modelPlacement(for anchor: ARPlaneAnchor, usesGeometry: Bool) -> ModelPlacement {
        let yRotation = simd_quatf(angle: anchor.planeExtent.rotationOnYAxis, axis: [0, 1, 0])

        if usesGeometry {
            // Custom mesh from ARPlaneGeometry vertices still needs extent rotation on iOS 16+.
            // ARSCNPlaneGeometry (Apple sample) applies this internally via update(from:).
            return ModelPlacement(position: anchor.center, orientation: yRotation)
        }

        // Rectangular fallback from planeExtent width/height (RealityKit generatePlane on local XZ).
        return ModelPlacement(position: anchor.center, orientation: yRotation)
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
