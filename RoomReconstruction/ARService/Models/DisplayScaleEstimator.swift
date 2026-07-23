//
//  DisplayScaleEstimator.swift
//  RoomReconstruction
//

import Foundation

struct DisplayScaleEstimate: Equatable {
    let measuredTagSizeM: Float
    let displayWidthM: Float
    let displayHeightM: Float
    let displayDiagonalM: Float
    let scaleFactor: Float
}

enum DisplayScaleEstimator {
    /// Infers external display size from a full-height centered AprilTag and ARKit auto scale.
    static func estimate(seedPhysicalWidth: Float, estimatedScaleFactor: Float) -> DisplayScaleEstimate {
        let measuredTagSize = seedPhysicalWidth * estimatedScaleFactor
        let displayHeight = measuredTagSize
        let displayWidth = measuredTagSize * DisplayMarkerLayout.displayAspectRatio
        let diagonal = displayHeight * sqrt(337) / 9 // √(16² + 9²) / 9 for 16:9

        return DisplayScaleEstimate(
            measuredTagSizeM: measuredTagSize,
            displayWidthM: displayWidth,
            displayHeightM: displayHeight,
            displayDiagonalM: diagonal,
            scaleFactor: estimatedScaleFactor
        )
    }
}
