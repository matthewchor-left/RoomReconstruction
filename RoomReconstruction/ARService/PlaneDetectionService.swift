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

enum FloorConfirmMode: Equatable {
    /// Operator must call `confirmFloor()`; classifier suggestion is highlight-only.
    case explicit
    /// Legacy path: classifier floor classification auto-confirms for downstream use.
    case automatic
}

@Observable
final class PlaneDetectionService: NSObject {

    private(set) var state = PlaneDetectionState.scanning
    var floorConfirmMode: FloorConfirmMode = .explicit

    private weak var arView: ARView?
    private weak var planeSyncQueue: PlaneSyncQueue?
    var allowsLiveSyncEnqueue = true
    var onSelectedFloorChanged: ((FloorPlaneInfo?) -> Void)?

    private var planeAnchors: [UUID: ARPlaneAnchor] = [:]
    private var planeEntities: [UUID: AnchorEntity] = [:]
    private var floorSelection = FloorSelectionModel()
    private var screenSelection = ScreenSelectionModel()
    private var lastNotifiedConfirmedFloorID: UUID?
    var screenSelectionFocusEnabled = false

    var hasConfirmedFloor: Bool {
        floorSelection.hasConfirmedFloor
    }

    var hasFloorCandidate: Bool {
        floorSelection.hasFloorCandidate
    }

    var hasConfirmedScreen: Bool {
        screenSelection.hasConfirmedScreen
    }

    var hasScreenCandidate: Bool {
        screenSelection.hasScreenCandidate
    }

    func confirmedScreenPlaneInfo() -> ScreenPlaneInfo? {
        screenPlaneInfo(for: screenSelection.confirmedScreenID)
    }

    // MARK: - Lifecycle

    func bind(arView: ARView, planeSyncQueue: PlaneSyncQueue) {
        self.arView = arView
        self.planeSyncQueue = planeSyncQueue
    }

    func unbind() {
        clearVisualization()
        planeAnchors.removeAll()
        floorSelection = FloorSelectionModel()
        screenSelection = ScreenSelectionModel()
        screenSelectionFocusEnabled = false
        lastNotifiedConfirmedFloorID = nil
        state = .scanning
        onSelectedFloorChanged?(nil)
        planeSyncQueue = nil
        arView = nil
    }

    func planeSnapshots() -> [PlaneSnapshot] {
        planeAnchors.values
            .sorted { $0.identifier.uuidString < $1.identifier.uuidString }
            .map { plane in
                PlaneSnapshot.make(
                    from: plane,
                    isSelectedFloor: floorSelection.isSelectedFloorForSync(planeID: plane.identifier)
                )
            }
    }

    func prepareForMapRestore() {
        clearVisualization()
        planeAnchors.removeAll()
        floorSelection = FloorSelectionModel()
        screenSelection = ScreenSelectionModel()
        screenSelectionFocusEnabled = false
        lastNotifiedConfirmedFloorID = nil
        onSelectedFloorChanged?(nil)
        state = PlaneDetectionState(
            statusText: "Map loaded — relocalize, then resume scanning to restore detections",
            floorDetected: false,
            floorHeight: nil,
            selectedFloor: nil,
            suggestedFloor: nil,
            candidateFloor: nil,
            selectedScreen: nil,
            candidateScreen: nil
        )
    }

    func resumeLiveSync(replacing remotePlaneIDs: [String]) {
        allowsLiveSyncEnqueue = true
        planeSyncQueue?.enqueueRemove(remotePlaneIDs, force: true)
        enqueueUpserts(for: Set(planeAnchors.keys))
    }

    func clearConfirmedFloor() {
        floorSelection.clearConfirmation()
        refreshAllPlaneAppearances()
        updateDetectionState(notifyFloorChanged: true)
    }

    func clearConfirmedScreen() {
        screenSelection.clearSelection()
        refreshAllPlaneAppearances()
        updateDetectionState()
    }

    func setScreenSelectionFocusEnabled(_ enabled: Bool) {
        guard screenSelectionFocusEnabled != enabled else { return }
        screenSelectionFocusEnabled = enabled
        refreshAllPlaneAppearances()
        updateDetectionState()
    }

    @discardableResult
    func selectScreenCandidate(id: UUID) -> Bool {
        guard screenSelectionFocusEnabled,
              let plane = planeAnchors[id],
              plane.alignment == .vertical else { return false }
        screenSelection.selectCandidate(id)
        refreshAllPlaneAppearances()
        updateDetectionState()
        return true
    }

    @discardableResult
    func selectScreenAtScreenPoint(_ point: CGPoint) -> Bool {
        guard screenSelectionFocusEnabled, let arView else { return false }
        let results = arView.raycast(from: point, allowing: .existingPlaneGeometry, alignment: .vertical)
        guard let hit = results.first,
              let planeAnchor = hit.anchor as? ARPlaneAnchor,
              planeAnchor.alignment == .vertical else {
            return false
        }
        return selectScreenCandidate(id: planeAnchor.identifier)
    }

    @discardableResult
    func confirmScreen() -> Bool {
        guard screenSelectionFocusEnabled,
              screenSelection.confirmScreen() != nil else { return false }
        refreshAllPlaneAppearances()
        updateDetectionState()
        return true
    }

    @discardableResult
    func selectFloorCandidate(id: UUID) -> Bool {
        guard let plane = planeAnchors[id], plane.alignment == .horizontal else { return false }
        floorSelection.selectCandidate(id)
        refreshAllPlaneAppearances()
        updateDetectionState()
        return true
    }

    @discardableResult
    func selectFloorAtScreenPoint(_ point: CGPoint) -> Bool {
        guard let arView else { return false }
        let results = arView.raycast(from: point, allowing: .existingPlaneGeometry, alignment: .horizontal)
        guard let hit = results.first,
              let planeAnchor = hit.anchor as? ARPlaneAnchor,
              planeAnchor.alignment == .horizontal else {
            return false
        }
        return selectFloorCandidate(id: planeAnchor.identifier)
    }

    @discardableResult
    func confirmFloor() -> Bool {
        guard floorSelection.confirmFloor() != nil else { return false }
        refreshAllPlaneAppearances()
        updateDetectionState(notifyFloorChanged: true)
        if let confirmedID = floorSelection.confirmedFloorID {
            enqueueConfirmedFloorSync(for: confirmedID)
        }
        return true
    }

    // MARK: - Incremental visualization

    private func handlePlaneAnchorUpdates(_ planes: [ARPlaneAnchor]) {
        guard let arView, !planes.isEmpty else { return }

        for planeAnchor in planes {
            planeAnchors[planeAnchor.identifier] = planeAnchor
        }

        updateSuggestedFloorID()

        for planeAnchor in planes {
            let color = planeColor(for: planeAnchor)
            addPlaneEntityIfNeeded(for: planeAnchor, color: color, in: arView)
            updatePlaneEntity(for: planeAnchor, color: color)
        }

        refreshChangedPlaneAppearances(
            changedIDs: Set(planes.map(\.identifier)),
            in: arView
        )

        enqueueUpserts(for: Set(planes.map(\.identifier)))
        updateDetectionState()
    }

    private func handlePlaneAnchorRemovals(_ removedIDs: [UUID]) {
        guard let arView else { return }

        if allowsLiveSyncEnqueue {
            planeSyncQueue?.enqueueRemove(removedIDs.map(\.uuidString))
        }

        for id in removedIDs {
            planeAnchors.removeValue(forKey: id)
            floorSelection.handleRemovedPlane(id)
            screenSelection.handleRemovedPlane(id)

            if let entity = planeEntities.removeValue(forKey: id) {
                arView.scene.removeAnchor(entity)
            }
        }

        updateSuggestedFloorID()
        refreshAllPlaneAppearances()
        enqueueUpserts(for: Set(planeAnchors.keys))
        updateDetectionState(notifyFloorChanged: true)
    }

    private func refreshAllPlanes() {
        guard let arView else { return }

        updateSuggestedFloorID()

        for planeAnchor in planeAnchors.values {
            let color = planeColor(for: planeAnchor)
            addPlaneEntityIfNeeded(for: planeAnchor, color: color, in: arView)
            updatePlaneEntity(for: planeAnchor, color: color)
        }

        purgeStalePlaneEntities(in: arView)
        updateDetectionState()
    }

    private func refreshAllPlaneAppearances() {
        guard let arView else { return }

        for planeAnchor in planeAnchors.values {
            let color = planeColor(for: planeAnchor)
            updatePlaneMaterial(for: planeAnchor.identifier, color: color)
        }
    }

    private func refreshChangedPlaneAppearances(changedIDs: Set<UUID>, in arView: ARView) {
        let highlightIDs = Set(
            [
                floorSelection.suggestedFloorID,
                floorSelection.candidateFloorID,
                floorSelection.confirmedFloorID,
                screenSelection.candidateScreenID,
                screenSelection.confirmedScreenID
            ].compactMap { $0 }
        )

        for id in highlightIDs.union(changedIDs) {
            guard planeAnchors[id] != nil else { continue }
            let color = planeColor(for: planeAnchors[id]!)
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

    private func enqueueUpserts(for ids: Set<UUID>) {
        guard allowsLiveSyncEnqueue, let planeSyncQueue else { return }
        for id in ids {
            guard let plane = planeAnchors[id] else { continue }
            planeSyncQueue.enqueueUpsert(
                PlaneSnapshot.make(
                    from: plane,
                    isSelectedFloor: floorSelection.isSelectedFloorForSync(planeID: id)
                )
            )
        }
    }

    private func enqueueConfirmedFloorSync(for id: UUID) {
        guard let plane = planeAnchors[id], let planeSyncQueue else { return }
        planeSyncQueue.enqueueUpsert(
            PlaneSnapshot.make(from: plane, isSelectedFloor: true)
        )
    }

    // MARK: - State

    private func updateDetectionState(notifyFloorChanged: Bool = false) {
        maybeAutoConfirmInAutomaticMode()

        let suggested = floorPlaneInfo(for: floorSelection.suggestedFloorID)
        let candidate = floorPlaneInfo(for: floorSelection.candidateFloorID)
        let confirmed = floorPlaneInfo(for: floorSelection.confirmedFloorID)
        let selectedScreen = screenPlaneInfo(for: screenSelection.confirmedScreenID)
        let candidateScreen = screenPlaneInfo(for: screenSelection.candidateScreenID)

        if screenSelectionFocusEnabled {
            state = screenSelectionState(
                confirmedFloor: confirmed,
                selectedScreen: selectedScreen,
                candidateScreen: candidateScreen
            )
        } else if let confirmed {
            state = confirmedFloorState(for: confirmed, suggested: suggested, candidate: candidate)
        } else if let candidate {
            state = candidateFloorState(for: candidate, suggested: suggested)
        } else if let suggested {
            state = suggestedFloorState(for: suggested)
        } else {
            state = PlaneDetectionState(
                statusText: scanningStatusText(),
                floorDetected: false,
                floorHeight: nil,
                selectedFloor: nil,
                suggestedFloor: nil,
                candidateFloor: nil,
                selectedScreen: nil,
                candidateScreen: nil
            )
        }

        let confirmedID = floorSelection.confirmedFloorID
        if notifyFloorChanged || confirmedID != lastNotifiedConfirmedFloorID {
            lastNotifiedConfirmedFloorID = confirmedID
            onSelectedFloorChanged?(state.selectedFloor)
        }
    }

    private func maybeAutoConfirmInAutomaticMode() {
        guard floorConfirmMode == .automatic,
              !floorSelection.hasConfirmedFloor,
              let candidateID = floorSelection.candidateFloorID,
              let plane = planeAnchors[candidateID],
              PlaneVisualizationStyle.isClassifiedAsFloor(plane) else {
            return
        }

        _ = floorSelection.confirmFloor()
    }

    private func screenSelectionState(
        confirmedFloor: FloorPlaneInfo?,
        selectedScreen: ScreenPlaneInfo?,
        candidateScreen: ScreenPlaneInfo?
    ) -> PlaneDetectionState {
        if let selectedScreen {
            return PlaneDetectionState(
                statusText: String(
                    format: "Confirmed screen: %@  %.2f × %.2f m",
                    selectedScreen.classificationLabel,
                    selectedScreen.width,
                    selectedScreen.height
                ),
                floorDetected: confirmedFloor != nil,
                floorHeight: confirmedFloor?.height,
                selectedFloor: confirmedFloor,
                suggestedFloor: nil,
                candidateFloor: nil,
                selectedScreen: selectedScreen,
                candidateScreen: candidateScreen
            )
        }

        if let candidateScreen {
            return PlaneDetectionState(
                statusText: String(
                    format: "Selected screen plane (%@)  %.2f × %.2f m — tap Confirm",
                    candidateScreen.classificationLabel.lowercased(),
                    candidateScreen.width,
                    candidateScreen.height
                ),
                floorDetected: confirmedFloor != nil,
                floorHeight: confirmedFloor?.height,
                selectedFloor: confirmedFloor,
                suggestedFloor: nil,
                candidateFloor: nil,
                selectedScreen: nil,
                candidateScreen: candidateScreen
            )
        }

        return PlaneDetectionState(
            statusText: "Tap a vertical plane in the view, then Confirm screen",
            floorDetected: confirmedFloor != nil,
            floorHeight: confirmedFloor?.height,
            selectedFloor: confirmedFloor,
            suggestedFloor: nil,
            candidateFloor: nil,
            selectedScreen: nil,
            candidateScreen: nil
        )
    }

    private func confirmedFloorState(
        for confirmed: FloorPlaneInfo,
        suggested: FloorPlaneInfo?,
        candidate: FloorPlaneInfo?
    ) -> PlaneDetectionState {
        PlaneDetectionState(
            statusText: String(
                format: "Confirmed floor: %@  %.2f × %.2f m  y=%.2f m",
                confirmed.classificationLabel,
                confirmed.width,
                confirmed.depth,
                confirmed.height
            ),
            floorDetected: true,
            floorHeight: confirmed.height,
            selectedFloor: confirmed,
            suggestedFloor: suggested,
            candidateFloor: candidate,
            selectedScreen: nil,
            candidateScreen: nil
        )
    }

    private func candidateFloorState(
        for candidate: FloorPlaneInfo,
        suggested: FloorPlaneInfo?
    ) -> PlaneDetectionState {
        let isSuggested = candidate.id == suggested?.id
        let prefix = isSuggested ? "Suggested floor" : "Selected plane"
        return PlaneDetectionState(
            statusText: String(
                format: "%@ (%@)  %.2f × %.2f m — tap Confirm",
                prefix,
                candidate.classificationLabel.lowercased(),
                candidate.width,
                candidate.depth
            ),
            floorDetected: false,
            floorHeight: candidate.height,
            selectedFloor: nil,
            suggestedFloor: suggested,
            candidateFloor: candidate,
            selectedScreen: nil,
            candidateScreen: nil
        )
    }

    private func suggestedFloorState(for suggested: FloorPlaneInfo) -> PlaneDetectionState {
        PlaneDetectionState(
            statusText: String(
                format: "Suggested floor (%@)  %.2f × %.2f m — tap to select, then Confirm",
                suggested.classificationLabel.lowercased(),
                suggested.width,
                suggested.depth
            ),
            floorDetected: false,
            floorHeight: suggested.height,
            selectedFloor: nil,
            suggestedFloor: suggested,
            candidateFloor: suggested,
            selectedScreen: nil,
            candidateScreen: nil
        )
    }

    private func floorPlaneInfo(for id: UUID?) -> FloorPlaneInfo? {
        guard let id, let plane = planeAnchors[id] else { return nil }
        return makeFloorPlaneInfo(from: plane)
    }

    private func screenPlaneInfo(for id: UUID?) -> ScreenPlaneInfo? {
        guard let id, let plane = planeAnchors[id], plane.alignment == .vertical else { return nil }
        return makeScreenPlaneInfo(from: plane)
    }

    private func makeScreenPlaneInfo(from plane: ARPlaneAnchor) -> ScreenPlaneInfo {
        let extent = plane.planeExtent
        return ScreenPlaneInfo(
            id: plane.identifier,
            transform: plane.transform,
            width: extent.width,
            height: extent.height,
            classificationLabel: PlaneVisualizationStyle.label(for: plane)
        )
    }

    private func makeFloorPlaneInfo(from plane: ARPlaneAnchor) -> FloorPlaneInfo {
        let extent = plane.planeExtent
        let position = plane.transform.columns.3
        return FloorPlaneInfo(
            id: plane.identifier,
            transform: plane.transform,
            width: extent.width,
            depth: extent.height,
            height: position.y,
            classificationLabel: PlaneVisualizationStyle.label(for: plane)
        )
    }

    private func planeColor(for plane: ARPlaneAnchor) -> UIColor {
        if screenSelectionFocusEnabled, plane.alignment == .vertical {
            return PlaneVisualizationStyle.color(
                for: plane,
                screenHighlightRole: screenSelection.highlightRole(for: plane.identifier)
            )
        }

        return PlaneVisualizationStyle.color(
            for: plane,
            highlightRole: floorSelection.highlightRole(for: plane.identifier)
        )
    }

    private func updateSuggestedFloorID() {
        let suggestedID = Self.suggestFloorAnchorID(
            from: planeAnchors.values.filter { $0.alignment == .horizontal }
        )
        floorSelection.updateSuggested(suggestedID)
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
        guard let mesh = PlaneMeshFactory.mesh(from: planeAnchor) else { return }

        let placement = PlaneMeshFactory.modelPlacement(for: planeAnchor)

        var material = SimpleMaterial()
        material.color = .init(tint: color)
        material.roughness = 1.0
        material.metallic = 0.0

        let model = ModelEntity(mesh: mesh, materials: [material])
        model.position = placement.position
        model.orientation = placement.orientation

        let anchorEntity = AnchorEntity(anchor: planeAnchor)
        anchorEntity.addChild(model)
        arView.scene.addAnchor(anchorEntity)
        planeEntities[planeAnchor.identifier] = anchorEntity
    }

    private func updatePlaneEntity(for planeAnchor: ARPlaneAnchor, color: UIColor) {
        guard let mesh = PlaneMeshFactory.mesh(from: planeAnchor),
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
        model.model = ModelComponent(mesh: mesh, materials: [material])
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

    static func suggestFloorAnchorID(from planes: [ARPlaneAnchor]) -> UUID? {
        guard !planes.isEmpty else { return nil }

        if ARPlaneAnchor.isClassificationSupported {
            let classifiedFloors = planes.filter { $0.classification == .floor }
            if let largestFloor = classifiedFloors.max(by: { area(of: $0) < area(of: $1) }) {
                return largestFloor.identifier
            }
        }

        return planes.min(by: { $0.transform.columns.3.y < $1.transform.columns.3.y })?.identifier
    }

    private static func area(of plane: ARPlaneAnchor) -> Float {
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
                selectedFloor: nil,
                suggestedFloor: nil,
                candidateFloor: nil,
                selectedScreen: nil,
                candidateScreen: nil
            )
        }
    }

    func sessionWasInterrupted(_ session: ARSession) {
        MainThread.perform {
            self.state = PlaneDetectionState(
                statusText: "AR session interrupted",
                floorDetected: false,
                floorHeight: nil,
                selectedFloor: nil,
                suggestedFloor: nil,
                candidateFloor: nil,
                selectedScreen: nil,
                candidateScreen: nil
            )
        }
    }

    func sessionInterruptionEnded(_ session: ARSession) {
        MainThread.perform {
            self.refreshAllPlanes()
        }
    }
}
