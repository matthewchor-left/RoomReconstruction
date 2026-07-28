//
//  PlaneVisualizationStyle.swift
//  RoomReconstruction
//

import ARKit
import UIKit

enum PlaneSelectionVisualizationMode: Equatable {
    case discovery
    case floorSelect
    case screenSelect
}

struct PlaneEdgeAppearance {
    enum Style: Equatable {
        case dashed
        case solid
    }

    let style: Style
    let color: UIColor
    let thicknessMeters: Float
}

struct PlaneOverlayAppearance {
    let showsFill: Bool
    let fillColor: UIColor
    let edge: PlaneEdgeAppearance?

    static let hidden = PlaneOverlayAppearance(showsFill: false, fillColor: .clear, edge: nil)
}

enum PlaneVisualizationStyle {

    static let activeFillAlpha: CGFloat = 0.18
    static let dimmedFillAlpha: CGFloat = 0.08

    static let dashedEdgeThicknessMeters: Float = 0.008
    static let solidEdgeThicknessMeters: Float = 0.01

    static let floorAccentColor = UIColor.systemGreen
    static let screenAccentColor = UIColor.systemTeal

    static func label(for plane: ARPlaneAnchor) -> String {
        guard ARPlaneAnchor.isClassificationSupported else {
            return alignmentLabel(for: plane.alignment)
        }

        switch plane.classification {
        case .floor: return "Floor"
        case .table: return "Table"
        case .wall: return "Wall"
        case .ceiling: return "Ceiling"
        case .door: return "Door"
        case .window: return "Window"
        case .seat: return "Seat"
        case .none: return alignmentLabel(for: plane.alignment)
        @unknown default: return "Plane"
        }
    }

    static func appearance(
        for plane: ARPlaneAnchor,
        mode: PlaneSelectionVisualizationMode,
        floorHighlight: FloorHighlightRole,
        screenHighlight: ScreenHighlightRole
    ) -> PlaneOverlayAppearance {
        appearance(
            alignment: plane.alignment,
            mode: mode,
            floorHighlight: floorHighlight,
            screenHighlight: screenHighlight
        )
    }

    static func appearance(
        alignment: ARPlaneAnchor.Alignment,
        mode: PlaneSelectionVisualizationMode,
        floorHighlight: FloorHighlightRole,
        screenHighlight: ScreenHighlightRole
    ) -> PlaneOverlayAppearance {
        switch mode {
        case .discovery:
            return discoveryAppearance(alignment: alignment)
        case .floorSelect:
            return floorSelectAppearance(alignment: alignment, highlight: floorHighlight)
        case .screenSelect:
            return screenSelectAppearance(alignment: alignment, highlight: screenHighlight)
        }
    }

    static func color(for plane: ARPlaneAnchor, highlightRole: FloorHighlightRole) -> UIColor {
        appearance(
            for: plane,
            mode: .discovery,
            floorHighlight: highlightRole,
            screenHighlight: .none
        ).fillColor
    }

    static func color(for plane: ARPlaneAnchor, screenHighlightRole: ScreenHighlightRole) -> UIColor {
        appearance(
            for: plane,
            mode: .discovery,
            floorHighlight: .none,
            screenHighlight: screenHighlightRole
        ).fillColor
    }

    static func color(for plane: ARPlaneAnchor, isSelectedFloor: Bool) -> UIColor {
        color(for: plane, highlightRole: isSelectedFloor ? .confirmed : .none)
    }

    static func isClassifiedAsFloor(_ plane: ARPlaneAnchor) -> Bool {
        guard ARPlaneAnchor.isClassificationSupported else { return true }
        return plane.classification == .floor
    }

    static func isConfirmedFloor(_ plane: ARPlaneAnchor) -> Bool {
        isClassifiedAsFloor(plane)
    }

    /// Legend entries for the UI, kept in sync with plane colors.
    static let legendItems: [(color: UIColor, label: String)] = [
        (floorAccentColor.withAlphaComponent(activeFillAlpha), "Horizontal plane"),
        (screenAccentColor.withAlphaComponent(activeFillAlpha), "Vertical plane"),
        (floorAccentColor.withAlphaComponent(dimmedFillAlpha), "Inactive horizontal"),
        (screenAccentColor.withAlphaComponent(dimmedFillAlpha), "Inactive vertical"),
    ]

    private static func accentColor(for alignment: ARPlaneAnchor.Alignment) -> UIColor {
        alignment == .horizontal ? floorAccentColor : screenAccentColor
    }

    private static func discoveryAppearance(alignment: ARPlaneAnchor.Alignment) -> PlaneOverlayAppearance {
        let accent = accentColor(for: alignment)
        return PlaneOverlayAppearance(
            showsFill: true,
            fillColor: accent.withAlphaComponent(activeFillAlpha),
            edge: PlaneEdgeAppearance(
                style: .dashed,
                color: accent,
                thicknessMeters: dashedEdgeThicknessMeters
            )
        )
    }

    private static func floorSelectAppearance(
        alignment: ARPlaneAnchor.Alignment,
        highlight: FloorHighlightRole
    ) -> PlaneOverlayAppearance {
        guard alignment == .horizontal else { return .hidden }

        switch highlight {
        case .candidate, .confirmed:
            return activeAppearance(accent: floorAccentColor)
        case .none:
            return dimmedAppearance(accent: floorAccentColor)
        }
    }

    private static func screenSelectAppearance(
        alignment: ARPlaneAnchor.Alignment,
        highlight: ScreenHighlightRole
    ) -> PlaneOverlayAppearance {
        guard alignment == .vertical else { return .hidden }

        switch highlight {
        case .candidate, .confirmed:
            return activeAppearance(accent: screenAccentColor)
        case .none:
            return dimmedAppearance(accent: screenAccentColor)
        }
    }

    private static func activeAppearance(accent: UIColor) -> PlaneOverlayAppearance {
        PlaneOverlayAppearance(
            showsFill: true,
            fillColor: accent.withAlphaComponent(activeFillAlpha),
            edge: PlaneEdgeAppearance(
                style: .solid,
                color: accent,
                thicknessMeters: solidEdgeThicknessMeters
            )
        )
    }

    private static func dimmedAppearance(accent: UIColor) -> PlaneOverlayAppearance {
        PlaneOverlayAppearance(
            showsFill: true,
            fillColor: accent.withAlphaComponent(dimmedFillAlpha),
            edge: PlaneEdgeAppearance(
                style: .dashed,
                color: accent,
                thicknessMeters: dashedEdgeThicknessMeters
            )
        )
    }

    private static func alignmentLabel(for alignment: ARPlaneAnchor.Alignment) -> String {
        switch alignment {
        case .horizontal: return "Horizontal plane"
        case .vertical: return "Vertical plane"
        @unknown default: return "Plane"
        }
    }
}
