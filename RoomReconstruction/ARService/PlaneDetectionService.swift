//
//  PlaneDetectionService.swift
//  RoomReconstruction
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
    private weak var planeSyncQueue: PlaneSyncQueue?
    var allowsLiveSyncEnqueue = true
    var onSelectedFloorChanged: ((FloorPlaneInfo?) -> Void)?

    private var planeAnchors: [UUID: ARPlaneAnchor] = [:]
    private var planeEntities: [UUID: AnchorEntity] = [:]
    private var selectedFloorID: UUID?

    // MARK: - Lifecycle

    func bind(arView: ARView, planeSyncQueue: PlaneSyncQueue) {
        self.arView = arView
        self.planeSyncQueue = planeSyncQueue
    }

    func unbind() {
        clearVisualization()
        planeAnchors.removeAll()
        selectedFloorID = nil
        state = .scanning
        onSelectedFloorChanged?(nil)
        planeSyncQueue?.reset()
        planeSyncQueue = nil
        arView = nil
    }

    func planeSnapshots() -> [PlaneSnapshot] {
        planeAnchors.values
            .sorted { $0.identifier.uuidString < $1.identifier.uuidString }
            .map { plane in
                PlaneSnapshot.make(
                    from: plane,
                    isSelectedFloor: plane.identifier == selectedFloorID
                )
            }
    }

    func prepareForMapRestore() {
        clearVisualization()
        planeAnchors.removeAll()
        selectedFloorID = nil
        onSelectedFloorChanged?(nil)
        state = PlaneDetectionState(
            statusText: "Map loaded — relocalize to resume plane detection",
            floorDetected: false,
            floorHeight: nil,
            selectedFloor: nil
        )
    }

    func resumeLiveSync(replacing remotePlaneIDs: [String]) {
        allowsLiveSyncEnqueue = true
        planeSyncQueue?.enqueueRemove(remotePlaneIDs, force: true)
        enqueueUpserts(for: Set(planeAnchors.keys), selectedFloorID: selectedFloorID)
    }

    // MARK: - Incremental visualization

    private func handlePlaneAnchorUpdates(_ planes: [ARPlaneAnchor]) {
        guard let arView, !planes.isEmpty else { return }

        let previousSelectedFloorID = selectedFloorID

        for planeAnchor in planes {
            planeAnchors[planeAnchor.identifier] = planeAnchor
        }

        let newSelectedFloorID = selectFloorAnchorID(
            from: planeAnchors.values.filter { $0.alignment == .horizontal }
        )
        selectedFloorID = newSelectedFloorID

        for planeAnchor in planes {
            let isSelectedFloor = planeAnchor.identifier == newSelectedFloorID
            let color = PlaneVisualizationStyle.color(for: planeAnchor, isSelectedFloor: isSelectedFloor)
            addPlaneEntityIfNeeded(for: planeAnchor, color: color, in: arView)
            updatePlaneEntity(for: planeAnchor, color: color)
        }

        if newSelectedFloorID != previousSelectedFloorID {
            refreshSelectionAppearance(
                previousSelectedFloorID: previousSelectedFloorID,
                newSelectedFloorID: newSelectedFloorID,
                excluding: Set(planes.map(\.identifier)),
                in: arView
            )
        }

        var changedIDs = Set(planes.map(\.identifier))
        if let previousSelectedFloorID {
            changedIDs.insert(previousSelectedFloorID)
        }
        if let newSelectedFloorID {
            changedIDs.insert(newSelectedFloorID)
        }
        enqueueUpserts(for: changedIDs, selectedFloorID: newSelectedFloorID)

        updateDetectionState()
    }

    private func handlePlaneAnchorRemovals(_ removedIDs: [UUID]) {
        guard let arView else { return }

        let previousSelectedFloorID = selectedFloorID
        if allowsLiveSyncEnqueue {
            planeSyncQueue?.enqueueRemove(removedIDs.map(\.uuidString))
        }

        for id in removedIDs {
            planeAnchors.removeValue(forKey: id)

            if let entity = planeEntities.removeValue(forKey: id) {
                arView.scene.removeAnchor(entity)
            }

            if selectedFloorID == id {
                selectedFloorID = nil
            }
        }

        let newSelectedFloorID = selectFloorAnchorID(
            from: planeAnchors.values.filter { $0.alignment == .horizontal }
        )
        selectedFloorID = newSelectedFloorID

        refreshSelectionAppearance(
            previousSelectedFloorID: previousSelectedFloorID,
            newSelectedFloorID: newSelectedFloorID,
            excluding: Set(removedIDs),
            in: arView
        )

        if let newSelectedFloorID {
            enqueueUpserts(for: Set([newSelectedFloorID]), selectedFloorID: newSelectedFloorID)
        }

        updateDetectionState()
    }

    private func refreshAllPlanes() {
        guard let arView else { return }

        selectedFloorID = selectFloorAnchorID(
            from: planeAnchors.values.filter { $0.alignment == .horizontal }
        )

        for planeAnchor in planeAnchors.values {
            let isSelectedFloor = planeAnchor.identifier == selectedFloorID
            let color = PlaneVisualizationStyle.color(for: planeAnchor, isSelectedFloor: isSelectedFloor)
            addPlaneEntityIfNeeded(for: planeAnchor, color: color, in: arView)
            updatePlaneEntity(for: planeAnchor, color: color)
        }

        purgeStalePlaneEntities(in: arView)
        updateDetectionState()
    }

    private func refreshSelectionAppearance(
        previousSelectedFloorID: UUID?,
        newSelectedFloorID: UUID?,
        excluding excludedIDs: Set<UUID>,
        in arView: ARView
    ) {
        let idsToRestyle = Set([previousSelectedFloorID, newSelectedFloorID].compactMap { $0 })
            .subtracting(excludedIDs)

        for id in idsToRestyle {
            guard let planeAnchor = planeAnchors[id] else { continue }
            let isSelectedFloor = id == newSelectedFloorID
            let color = PlaneVisualizationStyle.color(for: planeAnchor, isSelectedFloor: isSelectedFloor)
            updatePlaneMaterial(for: id, color: color)
        }
    }

    private func purgeStalePlaneEntities(in arView: ARView) {
        let validIDs = Set(planeAnchors.keys)
        for id in planeEntities.keys where !validIDs.contains(id) {
            if let entity = planeEntities.removeValue(forKey: id) {
                arView.scene.removeAnchor(entity)
            }
        }
    }

    private func enqueueUpserts(for ids: Set<UUID>, selectedFloorID: UUID?) {
        guard allowsLiveSyncEnqueue, let planeSyncQueue else { return }
        for id in ids {
            guard let plane = planeAnchors[id] else { continue }
            planeSyncQueue.enqueueUpsert(
                PlaneSnapshot.make(from: plane, isSelectedFloor: id == selectedFloorID)
            )
        }
    }

    // MARK: - State

    private func updateDetectionState() {
        if let floorID = selectedFloorID, let floor = planeAnchors[floorID] {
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

        onSelectedFloorChanged?(state.selectedFloor)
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

    // MARK: - Scene entities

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

    private func addPlaneEntityIfNeeded(
        for planeAnchor: ARPlaneAnchor,
        color: UIColor,
        in arView: ARView
    ) {
        guard planeEntities[planeAnchor.identifier] == nil else { return }
        guard let meshResult = PlaneMeshFactory.meshResult(from: planeAnchor) else { return }

        let placement = PlaneMeshFactory.modelPlacement(for: planeAnchor)

        var material = SimpleMaterial()
        material.color = .init(tint: color)
        material.roughness = 1.0
        material.metallic = 0.0

        let model = ModelEntity(mesh: meshResult.mesh, materials: [material])
        model.position = placement.position
        model.orientation = placement.orientation

        let anchorEntity = AnchorEntity(anchor: planeAnchor)
        anchorEntity.addChild(model)
        arView.scene.addAnchor(anchorEntity)
        planeEntities[planeAnchor.identifier] = anchorEntity
    }

    private func updatePlaneEntity(for planeAnchor: ARPlaneAnchor, color: UIColor) {
        guard let meshResult = PlaneMeshFactory.meshResult(from: planeAnchor),
              let anchorEntity = planeEntities[planeAnchor.identifier],
              let model = anchorEntity.children.first as? ModelEntity else {
            return
        }

        let placement = PlaneMeshFactory.modelPlacement(for: planeAnchor)

        var material = SimpleMaterial()
        material.color = .init(tint: color)
        material.roughness = 1.0
        material.metallic = 0.0

        model.position = placement.position
        model.orientation = placement.orientation
        model.model = ModelComponent(mesh: meshResult.mesh, materials: [material])
    }

    private func updatePlaneMaterial(for planeID: UUID, color: UIColor) {
        guard let model = planeEntities[planeID]?.children.first as? ModelEntity else { return }

        var material = SimpleMaterial()
        material.color = .init(tint: color)
        material.roughness = 1.0
        material.metallic = 0.0

        if let mesh = model.model?.mesh {
            model.model = ModelComponent(mesh: mesh, materials: [material])
        }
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
        let removedIDs = anchors.compactMap { $0 as? ARPlaneAnchor }.map(\.identifier)
        guard !removedIDs.isEmpty else { return }

        MainThread.perform {
            self.handlePlaneAnchorRemovals(removedIDs)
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
            self.refreshAllPlanes()
        }
    }
}
