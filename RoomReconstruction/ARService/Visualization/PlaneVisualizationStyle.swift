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

    static let selectedAlpha: CGFloat = 0.40
    static let classifiedAlpha: CGFloat = 0.22
    static let fallbackAlpha: CGFloat = 0.15

    static let candidateFillAlpha: CGFloat = 0.18
    static let suggestedFillAlpha: CGFloat = 0.10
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
        let classification: ARPlaneAnchor.Classification?
        if ARPlaneAnchor.isClassificationSupported {
            classification = plane.classification
        } else {
            classification = nil
        }

        return appearance(
            alignment: plane.alignment,
            classification: classification,
            mode: mode,
            floorHighlight: floorHighlight,
            screenHighlight: screenHighlight
        )
    }

    static func appearance(
        alignment: ARPlaneAnchor.Alignment,
        classification: ARPlaneAnchor.Classification?,
        mode: PlaneSelectionVisualizationMode,
        floorHighlight: FloorHighlightRole,
        screenHighlight: ScreenHighlightRole
    ) -> PlaneOverlayAppearance {
        switch mode {
        case .discovery:
            let fillColor = discoveryFillColor(
                alignment: alignment,
                classification: classification,
                floorHighlight: floorHighlight,
                screenHighlight: screenHighlight
            )
            return PlaneOverlayAppearance(showsFill: true, fillColor: fillColor, edge: nil)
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
        (floorAccentColor.withAlphaComponent(candidateFillAlpha), "Selected floor"),
        (floorAccentColor.withAlphaComponent(suggestedFillAlpha), "Suggested floor"),
        (screenAccentColor.withAlphaComponent(candidateFillAlpha), "Selected screen"),
        (UIColor.systemGreen.withAlphaComponent(classifiedAlpha), "Floor"),
        (UIColor.systemOrange.withAlphaComponent(classifiedAlpha), "Table"),
        (UIColor.systemPurple.withAlphaComponent(classifiedAlpha), "Wall"),
        (UIColor.systemCyan.withAlphaComponent(classifiedAlpha), "Ceiling"),
        (UIColor.systemBrown.withAlphaComponent(classifiedAlpha), "Door"),
        (UIColor.systemTeal.withAlphaComponent(classifiedAlpha), "Window"),
        (UIColor.systemYellow.withAlphaComponent(classifiedAlpha), "Seat"),
        (UIColor.systemGray.withAlphaComponent(fallbackAlpha), "Unclassified horizontal"),
        (UIColor.systemIndigo.withAlphaComponent(fallbackAlpha), "Unclassified vertical"),
    ]

    private static func floorSelectAppearance(
        alignment: ARPlaneAnchor.Alignment,
        highlight: FloorHighlightRole
    ) -> PlaneOverlayAppearance {
        guard alignment == .horizontal else { return .hidden }

        switch highlight {
        case .candidate, .confirmed:
            return PlaneOverlayAppearance(
                showsFill: true,
                fillColor: floorAccentColor.withAlphaComponent(candidateFillAlpha),
                edge: PlaneEdgeAppearance(
                    style: .solid,
                    color: floorAccentColor,
                    thicknessMeters: solidEdgeThicknessMeters
                )
            )
        case .suggested:
            return PlaneOverlayAppearance(
                showsFill: true,
                fillColor: floorAccentColor.withAlphaComponent(suggestedFillAlpha),
                edge: PlaneEdgeAppearance(
                    style: .dashed,
                    color: floorAccentColor,
                    thicknessMeters: dashedEdgeThicknessMeters
                )
            )
        case .none:
            return PlaneOverlayAppearance(
                showsFill: true,
                fillColor: floorAccentColor.withAlphaComponent(dimmedFillAlpha),
                edge: nil
            )
        }
    }

    private static func screenSelectAppearance(
        alignment: ARPlaneAnchor.Alignment,
        highlight: ScreenHighlightRole
    ) -> PlaneOverlayAppearance {
        guard alignment == .vertical else { return .hidden }

        switch highlight {
        case .candidate, .confirmed:
            return PlaneOverlayAppearance(
                showsFill: true,
                fillColor: screenAccentColor.withAlphaComponent(candidateFillAlpha),
                edge: PlaneEdgeAppearance(
                    style: .solid,
                    color: screenAccentColor,
                    thicknessMeters: solidEdgeThicknessMeters
                )
            )
        case .none:
            return PlaneOverlayAppearance(
                showsFill: true,
                fillColor: screenAccentColor.withAlphaComponent(dimmedFillAlpha),
                edge: nil
            )
        }
    }

    private static func discoveryFillColor(
        alignment: ARPlaneAnchor.Alignment,
        classification: ARPlaneAnchor.Classification?,
        floorHighlight: FloorHighlightRole,
        screenHighlight: ScreenHighlightRole
    ) -> UIColor {
        if alignment == .vertical {
            switch screenHighlight {
            case .confirmed, .candidate:
                return screenAccentColor.withAlphaComponent(selectedAlpha)
            case .none:
                break
            }
        }

        switch floorHighlight {
        case .confirmed, .candidate:
            return floorAccentColor.withAlphaComponent(selectedAlpha)
        case .suggested:
            if classification == .floor {
                return floorAccentColor.withAlphaComponent(classifiedAlpha)
            }
            return UIColor.systemYellow.withAlphaComponent(classifiedAlpha)
        case .none:
            break
        }

        if let classification {
            switch classification {
            case .floor:
                return floorAccentColor.withAlphaComponent(classifiedAlpha)
            case .table:
                return UIColor.systemOrange.withAlphaComponent(classifiedAlpha)
            case .wall:
                return UIColor.systemPurple.withAlphaComponent(classifiedAlpha)
            case .ceiling:
                return UIColor.systemCyan.withAlphaComponent(classifiedAlpha)
            case .door:
                return UIColor.systemBrown.withAlphaComponent(classifiedAlpha)
            case .window:
                return UIColor.systemTeal.withAlphaComponent(classifiedAlpha)
            case .seat:
                return UIColor.systemYellow.withAlphaComponent(classifiedAlpha)
            @unknown default:
                break
            }
        }

        switch alignment {
        case .horizontal:
            return UIColor.systemGray.withAlphaComponent(fallbackAlpha)
        case .vertical:
            return UIColor.systemIndigo.withAlphaComponent(fallbackAlpha)
        @unknown default:
            return UIColor.systemGray.withAlphaComponent(fallbackAlpha)
        }
    }

    private static func alignmentLabel(for alignment: ARPlaneAnchor.Alignment) -> String {
        switch alignment {
        case .horizontal: return "Horizontal plane"
        case .vertical: return "Vertical plane"
        @unknown default: return "Plane"
        }
    }
}
