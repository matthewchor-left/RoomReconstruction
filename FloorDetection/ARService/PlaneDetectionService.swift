//
//  PlaneDetectionService.swift
//  FloorDetection
//
//  Detects horizontal and vertical planes, highlights the floor, and renders overlays.
//

import ARKit
import Observation
import RealityKit
import UIKit

@Observable
final class PlaneDetectionService: NSObject {

    private(set) var state = PlaneDetectionState.scanning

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
            let style = PlaneVisualizationStyle.style(for: planeAnchor, isSelectedFloor: isSelectedFloor)
            upsertPlaneEntity(for: planeAnchor, color: style.color, in: arView)
        }

        let validIDs = Set(planeAnchors.keys)
        for id in planeEntities.keys where !validIDs.contains(id) {
            if let entity = planeEntities.removeValue(forKey: id) {
                arView.scene.removeAnchor(entity)
            }
        }

        if let floorID = newSelectedFloorID, let floor = planeAnchors[floorID] {
            if PlaneVisualizationStyle.isConfirmedFloor(floor) {
                updateConfirmedFloorState(with: floor)
            } else {
                updatePrimaryPlaneCandidateState(with: floor)
            }
        } else {
            state = PlaneDetectionState(
                statusText: scanningStatusText(),
                floorDetected: false,
                floorHeight: nil,
                selectedFloor: nil
            )
        }
    }

    private func updateConfirmedFloorState(with floor: ARPlaneAnchor) {
        let extent = floor.planeExtent
        let position = floor.transform.columns.3
        let label = PlaneVisualizationStyle.label(for: floor)

        state = PlaneDetectionState(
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

    private func updatePrimaryPlaneCandidateState(with plane: ARPlaneAnchor) {
        let extent = plane.planeExtent
        let position = plane.transform.columns.3
        let label = PlaneVisualizationStyle.label(for: plane)

        state = PlaneDetectionState(
            statusText: String(
                format: "Primary plane (%@), not confirmed as floor  %.2f × %.2f m",
                label.lowercased(),
                extent.width,
                extent.height
            ),
            floorDetected: false,
            floorHeight: position.y,
            selectedFloor: nil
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

    private func scanningStatusText() -> String {
        let planes = Array(planeAnchors.values)
        guard !planes.isEmpty else {
            return "Move phone slowly to scan floors and walls…"
        }

        var counts: [String: Int] = [:]
        for plane in planes {
            let label = PlaneVisualizationStyle.label(for: plane)
            counts[label, default: 0] += 1
        }

        let summary = counts
            .sorted { $0.key < $1.key }
            .map { label, count in "\(count) \(label.lowercased())" }
            .joined(separator: ", ")

        return "Scanning… \(summary)"
    }

    private func handlePlaneAnchorUpdates(_ planes: [ARPlaneAnchor]) {
        for planeAnchor in planes {
            planeAnchors[planeAnchor.identifier] = planeAnchor
        }
        refreshVisualization()
    }
}

// MARK: - ARSessionDelegate

extension PlaneDetectionService: ARSessionDelegate {

    func session(_ session: ARSession, didAdd anchors: [ARAnchor]) {
        let planes = anchors.compactMap { $0 as? ARPlaneAnchor }
        guard !planes.isEmpty else { return }

        MainThread.perform {
            self.handlePlaneAnchorUpdates(planes)
        }
    }

    func session(_ session: ARSession, didUpdate anchors: [ARAnchor]) {
        let planes = anchors.compactMap { $0 as? ARPlaneAnchor }
        guard !planes.isEmpty else { return }

        MainThread.perform {
            self.handlePlaneAnchorUpdates(planes)
        }
    }

    func session(_ session: ARSession, didRemove anchors: [ARAnchor]) {
        let removedIDs = anchors.map(\.identifier)
        guard !removedIDs.isEmpty else { return }

        MainThread.perform {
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
        MainThread.perform {
            self.state = PlaneDetectionState(
                statusText: "AR session failed: \(error.localizedDescription)",
                floorDetected: false,
                floorHeight: nil,
                selectedFloor: nil
            )
        }
    }

    func sessionWasInterrupted(_ session: ARSession) {
        MainThread.perform {
            self.state = PlaneDetectionState(
                statusText: "AR session interrupted",
                floorDetected: false,
                floorHeight: nil,
                selectedFloor: nil
            )
        }
    }

    func sessionInterruptionEnded(_ session: ARSession) {
        MainThread.perform {
            self.refreshVisualization()
        }
    }
}
