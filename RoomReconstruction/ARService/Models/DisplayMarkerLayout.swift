//
//  DisplayMarkerLayout.swift
//  RoomReconstruction
//

import Foundation

/// Pixel layout shared with the Unity `ScreenRegisterFrame` scene (1920×1080, centered tag).
enum DisplayMarkerLayout {
    static let displayWidthPx: Float = 1920
    static let displayHeightPx: Float = 1080
    static let tagWidthPx: Float = 1080
    static let tagHeightPx: Float = 1080

    static var tagWidthFraction: Float { tagWidthPx / displayWidthPx }
    static var tagHeightFraction: Float { tagHeightPx / displayHeightPx }
    static var displayAspectRatio: Float { displayWidthPx / displayHeightPx }
}
