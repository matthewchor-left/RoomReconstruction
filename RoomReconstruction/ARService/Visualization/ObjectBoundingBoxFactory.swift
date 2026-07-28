//
//  ObjectBoundingBoxFactory.swift
//  RoomReconstruction
//

import RealityKit
import UIKit
import simd

enum ObjectBoundingBoxFactory {

    /// Wireframe edges for a reference-object bounding box in anchor-local space.
    static func makeWireframeBox(
        center: SIMD3<Float>,
        extent: SIMD3<Float>,
        color: UIColor = .systemOrange
    ) -> Entity {
        let half = extent * 0.5
        let thickness = max(min(extent.x, extent.y, extent.z) * 0.02, 0.003)

        let corners: [SIMD3<Float>] = [
            center + SIMD3(-half.x, -half.y, -half.z),
            center + SIMD3( half.x, -half.y, -half.z),
            center + SIMD3( half.x, -half.y,  half.z),
            center + SIMD3(-half.x, -half.y,  half.z),
            center + SIMD3(-half.x,  half.y, -half.z),
            center + SIMD3( half.x,  half.y, -half.z),
            center + SIMD3( half.x,  half.y,  half.z),
            center + SIMD3(-half.x,  half.y,  half.z),
        ]

        let edges: [(Int, Int)] = [
            (0, 1), (1, 2), (2, 3), (3, 0),
            (4, 5), (5, 6), (6, 7), (7, 4),
            (0, 4), (1, 5), (2, 6), (3, 7),
        ]

        let root = Entity()
        for (startIndex, endIndex) in edges {
            root.addChild(
                edgeEntity(
                    from: corners[startIndex],
                    to: corners[endIndex],
                    thickness: thickness,
                    color: color
                )
            )
        }
        return root
    }

    static func makePolyline(
        points: [SIMD3<Float>],
        isClosed: Bool,
        thickness: Float = 0.015,
        color: UIColor = .systemMint
    ) -> Entity {
        let root = Entity()
        for (start, end) in zip(points, points.dropFirst()) {
            root.addChild(edgeEntity(from: start, to: end, thickness: thickness, color: color))
        }
        if isClosed, let start = points.first, let end = points.last {
            root.addChild(edgeEntity(from: end, to: start, thickness: thickness, color: color))
        }
        return root
    }

    static func makeDashedPolyline(
        points: [SIMD3<Float>],
        isClosed: Bool,
        dashLength: Float = 0.08,
        gapLength: Float = 0.05,
        thickness: Float = 0.015,
        color: UIColor = .systemMint
    ) -> Entity {
        let root = Entity()
        let segments = closedSegments(points: points, isClosed: isClosed)
        for (start, end) in segments {
            addDashedEdge(
                to: root,
                from: start,
                to: end,
                dashLength: dashLength,
                gapLength: gapLength,
                thickness: thickness,
                color: color
            )
        }
        return root
    }

    private static func closedSegments(
        points: [SIMD3<Float>],
        isClosed: Bool
    ) -> [(SIMD3<Float>, SIMD3<Float>)] {
        guard points.count >= 2 else { return [] }
        var segments = Array(zip(points, points.dropFirst()))
        if isClosed, let first = points.first, let last = points.last {
            segments.append((last, first))
        }
        return segments
    }

    private static func addDashedEdge(
        to root: Entity,
        from start: SIMD3<Float>,
        to end: SIMD3<Float>,
        dashLength: Float,
        gapLength: Float,
        thickness: Float,
        color: UIColor
    ) {
        let delta = end - start
        let length = simd_length(delta)
        guard length > 0.0001 else { return }

        let direction = delta / length
        var traveled: Float = 0
        var drawing = true

        while traveled < length {
            let span = drawing ? dashLength : gapLength
            let next = min(traveled + span, length)
            if drawing {
                let segmentStart = start + direction * traveled
                let segmentEnd = start + direction * next
                root.addChild(
                    edgeEntity(
                        from: segmentStart,
                        to: segmentEnd,
                        thickness: thickness,
                        color: color
                    )
                )
            }
            traveled = next
            drawing.toggle()
        }
    }

    private static func edgeEntity(
        from start: SIMD3<Float>,
        to end: SIMD3<Float>,
        thickness: Float,
        color: UIColor
    ) -> ModelEntity {
        let delta = end - start
        let length = simd_length(delta)
        guard length > 0.0001 else {
            return ModelEntity()
        }

        let mesh = MeshResource.generateBox(
            width: thickness,
            height: thickness,
            depth: length
        )
        var material = UnlitMaterial()
        material.color = .init(tint: color)

        let entity = ModelEntity(mesh: mesh, materials: [material])
        entity.position = (start + end) * 0.5
        entity.orientation = rotation(from: SIMD3(0, 0, 1), to: delta / length)
        return entity
    }

    private static func rotation(from source: SIMD3<Float>, to destination: SIMD3<Float>) -> simd_quatf {
        let sourceUnit = simd_normalize(source)
        let destinationUnit = simd_normalize(destination)
        let dotProduct = simd_dot(sourceUnit, destinationUnit)

        if dotProduct > 0.999_999 {
            return simd_quatf()
        }
        if dotProduct < -0.999_999 {
            let perpendicular = simd_normalize(simd_cross(sourceUnit, SIMD3(1, 0, 0)))
            let axis = simd_length_squared(perpendicular) < 0.000_1
                ? simd_normalize(simd_cross(sourceUnit, SIMD3(0, 1, 0)))
                : perpendicular
            return simd_quatf(angle: .pi, axis: axis)
        }

        let axis = simd_cross(sourceUnit, destinationUnit)
        let angle = acos(min(max(dotProduct, -1), 1))
        return simd_quatf(angle: angle, axis: simd_normalize(axis))
    }
}
