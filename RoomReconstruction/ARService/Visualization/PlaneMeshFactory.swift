//
//  PlaneMeshFactory.swift
//  RoomReconstruction
//

import ARKit
import RealityKit

/// Builds RealityKit meshes from ARKit plane geometry.
enum PlaneMeshFactory {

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
    static func modelPlacement(for anchor: ARPlaneAnchor) -> ModelPlacement {
        let yRotation = simd_quatf(angle: anchor.planeExtent.rotationOnYAxis, axis: [0, 1, 0])
        return ModelPlacement(position: anchor.center, orientation: yRotation)
    }

    /// Convex boundary polygon from `ARPlaneAnchor.geometry`, falling back to extent corners.
    static func boundaryPolygonPoints(for anchor: ARPlaneAnchor) -> [SIMD3<Float>] {
        let boundary = anchor.geometry.boundaryVertices.map { SIMD3<Float>($0) }
        if boundary.count >= 3 {
            return boundary
        }
        return extentRectangleFallbackPoints(for: anchor)
    }

    /// Extent rectangle corners in anchor-local space (apply `modelPlacement` on the edge entity).
    private static func extentRectangleFallbackPoints(for anchor: ARPlaneAnchor) -> [SIMD3<Float>] {
        let extent = anchor.planeExtent
        let halfWidth = extent.width * 0.5
        let halfDepth = extent.height * 0.5
        let localCorners = [
            SIMD3<Float>(-halfWidth, 0, -halfDepth),
            SIMD3(halfWidth, 0, -halfDepth),
            SIMD3(halfWidth, 0, halfDepth),
            SIMD3(-halfWidth, 0, halfDepth),
        ]
        let rotation = simd_quatf(angle: extent.rotationOnYAxis, axis: [0, 1, 0])
        return localCorners.map { simd_act(rotation, $0) }
    }

    /// Geometry mesh when possible; rectangular fallback for early/incomplete detections.
    static func mesh(from anchor: ARPlaneAnchor) -> MeshResource? {
        if let geometryMesh = mesh(from: anchor.geometry) {
            return geometryMesh
        }

        let extent = anchor.planeExtent
        let width = max(extent.width, 0.05)
        let depth = max(extent.height, 0.05)
        let fallbackMesh = MeshResource.generatePlane(width: width, depth: depth)
        return fallbackMesh
    }
}
