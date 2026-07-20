//
//  ObjectAxisFactory.swift
//  RoomReconstruction
//

import RealityKit
import UIKit
import simd

enum ObjectAxisFactory {

    /// RGB axes at the reference-object origin: +X red, +Y green, +Z blue.
    static func makeOriginAxes(extent: SIMD3<Float>) -> Entity {
        let axisLength = scaledAxisLength(for: extent)
        let thickness = axisLength * 0.08

        let axes = Entity()

        axes.addChild(axisArm(
            color: .systemRed,
            size: SIMD3(axisLength, thickness, thickness),
            position: SIMD3(axisLength * 0.5, 0, 0)
        ))
        axes.addChild(axisArm(
            color: .systemGreen,
            size: SIMD3(thickness, axisLength, thickness),
            position: SIMD3(0, axisLength * 0.5, 0)
        ))
        axes.addChild(axisArm(
            color: .systemBlue,
            size: SIMD3(thickness, thickness, axisLength),
            position: SIMD3(0, 0, axisLength * 0.5)
        ))

        return axes
    }

    private static func scaledAxisLength(for extent: SIMD3<Float>) -> Float {
        let ratio: Float = 0.25
        let minLength: Float = 0.05
        let maxLength: Float = 0.2
        let scaled = min(extent.x, extent.y, extent.z) * ratio
        return max(min(scaled, maxLength), minLength)
    }

    private static func axisArm(
        color: UIColor,
        size: SIMD3<Float>,
        position: SIMD3<Float>
    ) -> ModelEntity {
        let mesh = MeshResource.generateBox(
            width: size.x,
            height: size.y,
            depth: size.z
        )
        var material = UnlitMaterial()
        material.color = .init(tint: color)

        let arm = ModelEntity(mesh: mesh, materials: [material])
        arm.position = position
        return arm
    }
}
