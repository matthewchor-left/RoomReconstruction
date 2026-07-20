//
//  PointCloudMeshFactory.swift
//  RoomReconstruction
//

import ARKit
import RealityKit

/// Builds a single mesh that represents many sparse ARKit feature points.
enum PointCloudMeshFactory {

    private static let cubeIndices: [UInt32] = [
        0, 1, 2, 0, 2, 3,
        4, 6, 5, 4, 7, 6,
        0, 4, 5, 0, 5, 1,
        2, 6, 7, 2, 7, 3,
        0, 3, 7, 0, 7, 4,
        1, 5, 6, 1, 6, 2
    ]

    private static let cubeCorners: [SIMD3<Float>] = [
        SIMD3(-1, -1, -1), SIMD3(1, -1, -1), SIMD3(1, 1, -1), SIMD3(-1, 1, -1),
        SIMD3(-1, -1, 1), SIMD3(1, -1, 1), SIMD3(1, 1, 1), SIMD3(-1, 1, 1)
    ]

    static func mesh(
        from pointCloud: ARPointCloud,
        pointRadius: Float = 0.003,
        maxPoints: Int = 4_000
    ) -> MeshResource? {
        mesh(from: pointCloud.points, pointRadius: pointRadius, maxPoints: maxPoints)
    }

    static func mesh(
        from positions: [SIMD3<Float>],
        pointRadius: Float = 0.003,
        maxPoints: Int = 4_000
    ) -> MeshResource? {
        guard !positions.isEmpty else { return nil }

        let limitedPositions: [SIMD3<Float>]
        if positions.count > maxPoints {
            let stride = max(1, positions.count / maxPoints)
            limitedPositions = Swift.stride(from: 0, to: positions.count, by: stride).map { positions[$0] }
        } else {
            limitedPositions = positions
        }

        var meshPositions: [SIMD3<Float>] = []
        meshPositions.reserveCapacity(limitedPositions.count * cubeCorners.count)

        var indices: [UInt32] = []
        indices.reserveCapacity(limitedPositions.count * cubeIndices.count)

        for (pointIndex, center) in limitedPositions.enumerated() {
            let baseIndex = UInt32(pointIndex * cubeCorners.count)
            meshPositions.append(contentsOf: cubeCorners.map { center + $0 * pointRadius })
            indices.append(contentsOf: cubeIndices.map { $0 + baseIndex })
        }

        var descriptor = MeshDescriptor(name: "SparsePointCloud")
        descriptor.positions = MeshBuffers.Positions(meshPositions)
        descriptor.primitives = .triangles(indices)

        return try? MeshResource.generate(from: [descriptor])
    }
}
