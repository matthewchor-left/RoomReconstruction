//
//  PlaneVisualizationStyle.swift
//  RoomReconstruction
//

import ARKit
import UIKit

enum PlaneVisualizationStyle {

    static let selectedAlpha: CGFloat = 0.40
    static let classifiedAlpha: CGFloat = 0.22
    static let fallbackAlpha: CGFloat = 0.15

    struct Style {
        let label: String
        let color: UIColor
    }

    static func style(for plane: ARPlaneAnchor, isSelectedFloor: Bool) -> Style {
        let label = label(for: plane)
        let color = color(for: plane, isSelectedFloor: isSelectedFloor)
        return Style(label: label, color: color)
    }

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

    static func color(for plane: ARPlaneAnchor, isSelectedFloor: Bool) -> UIColor {
        if isSelectedFloor {
            return UIColor.systemGreen.withAlphaComponent(selectedAlpha)
        }

        if ARPlaneAnchor.isClassificationSupported {
            switch plane.classification {
            case .floor:
                return UIColor.systemGreen.withAlphaComponent(classifiedAlpha)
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
            case .none:
                break
            @unknown default:
                break
            }
        }

        switch plane.alignment {
        case .horizontal:
            return UIColor.systemGray.withAlphaComponent(fallbackAlpha)
        case .vertical:
            return UIColor.systemIndigo.withAlphaComponent(fallbackAlpha)
        @unknown default:
            return UIColor.systemGray.withAlphaComponent(fallbackAlpha)
        }
    }

    static func isConfirmedFloor(_ plane: ARPlaneAnchor) -> Bool {
        guard ARPlaneAnchor.isClassificationSupported else { return true }
        return plane.classification == .floor
    }

    private static func alignmentLabel(for alignment: ARPlaneAnchor.Alignment) -> String {
        switch alignment {
        case .horizontal: return "Horizontal plane"
        case .vertical: return "Vertical plane"
        @unknown default: return "Plane"
        }
    }

    /// Legend entries for the UI, kept in sync with plane colors.
    static let legendItems: [(color: UIColor, label: String)] = [
        (UIColor.systemGreen.withAlphaComponent(selectedAlpha), "Selected floor"),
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
}
