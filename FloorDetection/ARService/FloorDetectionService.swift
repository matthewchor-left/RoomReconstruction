//
//  FloorDetectionService.swift
//  FloorDetection
//
//  Detects floor planes and renders overlays in the AR scene.
//

import ARKit
import Observation
import RealityKit
import UIKit

/// Detects horizontal and vertical planes, selects the floor, and visualizes surfaces in `ARView`.
@Observable
final class FloorDetectionService: NSObject {

    private(set) var state = FloorDetectionState.scanning

    private weak var arView: ARView?

    private var planeAnchors: [UUID: ARPlaneAnchor] = [:]
    private var planeEntities: [UUID: AnchorEntity] = [:]
    private var selectedFloorID: UUID?

    // MARK: - Lifecycle

    func bind(arView: ARView) {
        self.arView = arView
    }

    func unbind() {
        clearVisualization()
        planeAnchors.removeAll()
        selectedFloorID = nil
        state = .scanning
        arView = nil
    }

    // MARK: - Visualization

    private func refreshVisualization() {
        guard let arView else { return }

        let horizontalPlanes = planeAnchors.values.filter { $0.alignment == .horizontal }
        let newSelectedFloorID = selectFloorAnchorID(from: horizontalPlanes)
        selectedFloorID = newSelectedFloorID

        for planeAnchor in planeAnchors.values {
            let isSelectedFloor = planeAnchor.identifier == newSelectedFloorID
            let color = color(for: planeAnchor, isSelectedFloor: isSelectedFloor)
            upsertPlaneEntity(for: planeAnchor, color: color, in: arView)
        }

        let validIDs = Set(planeAnchors.keys)
        for id in planeEntities.keys where !validIDs.contains(id) {
            if let entity = planeEntities.removeValue(forKey: id) {
                arView.scene.removeAnchor(entity)
            }
        }

        if let floorID = newSelectedFloorID, let floor = planeAnchors[floorID] {
            updateState(with: floor)
        } else {
            state = FloorDetectionState(
                statusText: scanningStatusText(),
                floorDetected: false,
                floorHeight: nil,
                selectedFloor: nil
            )
        }
    }

    private func updateState(with floor: ARPlaneAnchor) {
        let extent = floor.planeExtent
        let position = floor.transform.columns.3
        let label = classificationLabel(for: floor)

        state = FloorDetectionState(
            statusText: String(
                format: "%@  %.2f × %.2f m  y=%.2f m",
                label,
                extent.width,
                extent.height,
                position.y
            ),
            floorDetected: true,
            floorHeight: position.y,
            selectedFloor: FloorPlaneInfo(
                id: floor.identifier,
                transform: floor.transform,
                width: extent.width,
                depth: extent.height,
                height: position.y,
                classificationLabel: label
            )
        )
    }

    private func clearVisualization() {
        guard let arView else {
            planeEntities.removeAll()
            return
        }

        for entity in planeEntities.values {
            arView.scene.removeAnchor(entity)
        }
        planeEntities.removeAll()
    }

    private func upsertPlaneEntity(
        for planeAnchor: ARPlaneAnchor,
        color: UIColor,
        in arView: ARView
    ) {
        let extent = planeAnchor.planeExtent
        let width = max(extent.width, 0.05)
        let depth = max(extent.height, 0.05)
        let mesh = MeshResource.generatePlane(width: width, depth: depth)

        var material = SimpleMaterial()
        material.color = .init(tint: color)
        material.roughness = 1.0
        material.metallic = 0.0

        if let existingAnchor = planeEntities[planeAnchor.identifier] {
            existingAnchor.transform = Transform(matrix: planeAnchor.transform)

            if let model = existingAnchor.children.first as? ModelEntity {
                model.model = ModelComponent(mesh: mesh, materials: [material])
                model.orientation = simd_quatf(angle: extent.rotationOnYAxis, axis: [0, 1, 0])
            }
            return
        }

        let model = ModelEntity(mesh: mesh, materials: [material])
        model.orientation = simd_quatf(angle: extent.rotationOnYAxis, axis: [0, 1, 0])

        let anchorEntity = AnchorEntity(world: planeAnchor.transform)
        anchorEntity.addChild(model)
        arView.scene.addAnchor(anchorEntity)
        planeEntities[planeAnchor.identifier] = anchorEntity
    }

    // MARK: - Floor selection

    private func selectFloorAnchorID(from planes: [ARPlaneAnchor]) -> UUID? {
        guard !planes.isEmpty else { return nil }

        if ARPlaneAnchor.isClassificationSupported {
            let classifiedFloors = planes.filter { $0.classification == .floor }
            if let largestFloor = classifiedFloors.max(by: { area(of: $0) < area(of: $1) }) {
                return largestFloor.identifier
            }
        }

        return planes.min(by: { $0.transform.columns.3.y < $1.transform.columns.3.y })?.identifier
    }

    private func area(of plane: ARPlaneAnchor) -> Float {
        plane.planeExtent.width * plane.planeExtent.height
    }

    private func color(for plane: ARPlaneAnchor, isSelectedFloor: Bool) -> UIColor {
        if isSelectedFloor {
            return UIColor.systemGreen.withAlphaComponent(0.40)
        }

        let alpha: CGFloat = 0.22
        if ARPlaneAnchor.isClassificationSupported {
            switch plane.classification {
            case .floor:
                return UIColor.systemGreen.withAlphaComponent(alpha)
            case .table:
                return UIColor.systemOrange.withAlphaComponent(alpha)
            case .wall:
                return UIColor.systemPurple.withAlphaComponent(alpha)
            case .ceiling:
                return UIColor.systemCyan.withAlphaComponent(alpha)
            case .door:
                return UIColor.systemBrown.withAlphaComponent(alpha)
            case .window:
                return UIColor.systemTeal.withAlphaComponent(alpha)
            case .seat:
                return UIColor.systemYellow.withAlphaComponent(alpha)
            case .none:
                break
            @unknown default:
                break
            }
        }

        switch plane.alignment {
        case .horizontal:
            return UIColor.systemBlue.withAlphaComponent(0.15)
        case .vertical:
            return UIColor.systemIndigo.withAlphaComponent(0.15)
        @unknown default:
            return UIColor.systemGray.withAlphaComponent(0.15)
        }
    }

    private func classificationLabel(for plane: ARPlaneAnchor) -> String {
        guard ARPlaneAnchor.isClassificationSupported else {
            switch plane.alignment {
            case .horizontal:
                return "Horizontal plane"
            case .vertical:
                return "Vertical plane"
            @unknown default:
                return "Plane"
            }
        }

        switch plane.classification {
        case .floor:
            return "Floor"
        case .table:
            return "Table"
        case .wall:
            return "Wall"
        case .ceiling:
            return "Ceiling"
        case .door:
            return "Door"
        case .window:
            return "Window"
        case .seat:
            return "Seat"
        case .none:
            switch plane.alignment {
            case .horizontal:
                return "Horizontal plane"
            case .vertical:
                return "Vertical plane"
            @unknown default:
                return "Plane"
            }
        @unknown default:
            return "Plane"
        }
    }

    private func scanningStatusText() -> String {
        let planes = Array(planeAnchors.values)
        guard !planes.isEmpty else {
            return "Move phone slowly to scan floors and walls…"
        }

        var counts: [String: Int] = [:]
        for plane in planes {
            let label = classificationLabel(for: plane)
            counts[label, default: 0] += 1
        }

        let summary = counts
            .sorted { $0.key < $1.key }
            .map { label, count in "\(count) \(label.lowercased())" }
            .joined(separator: ", ")

        return "Scanning… \(summary)"
    }

    private func performOnMain(_ block: @escaping () -> Void) {
        if Thread.isMainThread {
            block()
        } else {
            DispatchQueue.main.async(execute: block)
        }
    }
}

// MARK: - ARSessionDelegate

extension FloorDetectionService: ARSessionDelegate {

    func session(_ session: ARSession, didAdd anchors: [ARAnchor]) {
        let planes = anchors.compactMap { $0 as? ARPlaneAnchor }
        guard !planes.isEmpty else { return }

        performOnMain {
            for planeAnchor in planes {
                self.planeAnchors[planeAnchor.identifier] = planeAnchor
            }
            self.refreshVisualization()
        }
    }

    func session(_ session: ARSession, didUpdate anchors: [ARAnchor]) {
        let planes = anchors.compactMap { $0 as? ARPlaneAnchor }
        guard !planes.isEmpty else { return }

        performOnMain {
            for planeAnchor in planes {
                self.planeAnchors[planeAnchor.identifier] = planeAnchor
            }
            self.refreshVisualization()
        }
    }

    func session(_ session: ARSession, didRemove anchors: [ARAnchor]) {
        let removedIDs = anchors.map(\.identifier)
        guard !removedIDs.isEmpty else { return }

        performOnMain {
            for id in removedIDs {
                self.planeAnchors.removeValue(forKey: id)

                if let entity = self.planeEntities.removeValue(forKey: id) {
                    self.arView?.scene.removeAnchor(entity)
                }

                if self.selectedFloorID == id {
                    self.selectedFloorID = nil
                }
            }
            self.refreshVisualization()
        }
    }

    func session(_ session: ARSession, didFailWithError error: Error) {
        performOnMain {
            self.state = FloorDetectionState(
                statusText: "AR session failed: \(error.localizedDescription)",
                floorDetected: false,
                floorHeight: nil,
                selectedFloor: nil
            )
        }
    }

    func sessionWasInterrupted(_ session: ARSession) {
        performOnMain {
            self.state.statusText = "AR session interrupted"
        }
    }

    func sessionInterruptionEnded(_ session: ARSession) {
        performOnMain {
            self.state.statusText = "Move phone slowly to scan floors and walls…"
        }
    }
}
