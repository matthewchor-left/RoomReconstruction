//
//  PlayingAreaGeometry.swift
//  RoomReconstruction
//

import Foundation
import simd

enum PlayingAreaCaptureState: String, Codable, Equatable {
    case idle
    case capturing
    case completed
}

struct FloorPlaneProjection: Equatable {
    let id: String
    let origin: SIMD3<Float>
    let normal: SIMD3<Float>

    init?(floor: FloorPlaneInfo) {
        let normal = simd_make_float3(floor.transform.columns.1)
        guard simd_length_squared(normal) > 0.000_001 else {
            return nil
        }

        id = floor.id.uuidString
        origin = floor.position
        self.normal = simd_normalize(normal)
    }

    func project(_ point: SIMD3<Float>) -> SIMD3<Float> {
        point - simd_dot(point - origin, normal) * normal
    }

    func project(_ points: [SIMD3<Float>]) -> [SIMD3<Float>] {
        points.map(project)
    }
}

enum PlayingAreaGeometry {
    static let minimumSampleDistance: Float = 0.1

    static func shouldAppend(
        _ point: SIMD3<Float>,
        to vertices: [SIMD3<Float>],
        minimumDistance: Float = minimumSampleDistance
    ) -> Bool {
        guard let previous = vertices.last else { return true }
        return simd_distance(point, previous) >= minimumDistance
    }

    static func isValidClosedPolygon(_ vertices: [SIMD3<Float>]) -> Bool {
        var distinctVertices: [SIMD3<Float>] = []

        for vertex in vertices where !distinctVertices.contains(where: {
            simd_distance(vertex, $0) < minimumSampleDistance
        }) {
            distinctVertices.append(vertex)
            if distinctVertices.count == 3 {
                return true
            }
        }

        return false
    }

    static func center(of vertices: [SIMD3<Float>]) -> [Float]? {
        guard !vertices.isEmpty else { return nil }

        var sum = SIMD3<Float>(repeating: 0)
        for vertex in vertices {
            sum += vertex
        }

        let average = sum / Float(vertices.count)
        return [average.x, average.y, average.z]
    }
}
