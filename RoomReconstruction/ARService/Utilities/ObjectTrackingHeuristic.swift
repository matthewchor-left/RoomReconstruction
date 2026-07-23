//
//  ObjectTrackingHeuristic.swift
//  RoomReconstruction
//
//  ARObjectAnchor does not conform to ARTrackable on iOS, so tracking
//  visibility is inferred from camera pose and viewport projection.
//

import ARKit
import RealityKit
import UIKit

enum ObjectTrackingHeuristic {

    static func interfaceOrientation(for view: ARView) -> UIInterfaceOrientation {
        view.window?.windowScene?.effectiveGeometry.interfaceOrientation ?? .portrait
    }

    static func isAnchorVisible(
        _ anchor: ARObjectAnchor,
        camera: ARCamera,
        orientation: UIInterfaceOrientation,
        viewportSize: CGSize
    ) -> Bool {
        guard case .normal = camera.trackingState else { return false }
        guard viewportSize.width > 0, viewportSize.height > 0 else { return false }

        let worldPosition = simd_make_float3(anchor.transform.columns.3)
        guard isWorldPositionInFrontOfCamera(worldPosition, cameraTransform: camera.transform) else {
            return false
        }

        let projected = camera.projectPoint(
            worldPosition,
            orientation: orientation,
            viewportSize: viewportSize
        )

        // projectPoint returns (-1, -1) when the point is behind the camera.
        guard projected.x >= 0, projected.y >= 0 else { return false }

        let margin: CGFloat = 24
        return projected.x <= viewportSize.width + margin
            && projected.y <= viewportSize.height + margin
            && projected.x >= -margin
            && projected.y >= -margin
    }

    private static func isWorldPositionInFrontOfCamera(
        _ worldPosition: SIMD3<Float>,
        cameraTransform: simd_float4x4
    ) -> Bool {
        let cameraSpace = cameraTransform.inverse * SIMD4<Float>(
            worldPosition.x,
            worldPosition.y,
            worldPosition.z,
            1
        )
        // ARCamera looks down local -Z.
        return -cameraSpace.z > 0.05
    }
}
