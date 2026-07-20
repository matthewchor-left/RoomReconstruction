//
//  ObjectDetectionService.swift
//  RoomReconstruction
//
//  Detects the scanned playground reference object and visualizes it in the AR scene.
//

import ARKit
import Observation
import RealityKit
import UIKit

@Observable
final class ObjectDetectionService: NSObject {

    private(set) var state = ObjectDetectionState.searching

    private weak var arView: ARView?
    private var referenceObject: ARReferenceObject?
    private var objectEntities: [UUID: AnchorEntity] = [:]

    /// Reference objects for the active AR session configuration.
    var detectionObjects: Set<ARReferenceObject> {
        guard let referenceObject else { return [] }
        return [referenceObject]
    }

    // MARK: - Lifecycle

    func bind(arView: ARView) {
        self.arView = arView
        loadReferenceObjectIfNeeded()
    }

    func unbind() {
        clearVisualization()
        state = .searching
        arView = nil
    }

    // MARK: - Reference object setup

    private func loadReferenceObjectIfNeeded() {
        do {
            referenceObject = try PlaygroundReferenceObject.load()
            let model = ReferenceObjectModelInfo(
                name: referenceObject?.name ?? PlaygroundReferenceObject.resourceName,
                center: referenceObject!.center,
                extent: referenceObject!.extent
            )
            state = ObjectDetectionState(
                statusText: "Point camera at the scanned playground object",
                isDetected: false,
                isReferenceObjectLoaded: true,
                referenceModel: model,
                detectedObject: nil
            )
        } catch {
            referenceObject = nil
            state = ObjectDetectionState(
                statusText: error.localizedDescription,
                isDetected: false,
                isReferenceObjectLoaded: false,
                referenceModel: nil,
                detectedObject: nil
            )
        }
    }

    private var searchingStatusText: String {
        state.isReferenceObjectLoaded
            ? "Point camera at the scanned playground object"
            : state.statusText
    }

    // MARK: - Visualization

    private func handleObjectAnchorsAdded(_ objectAnchors: [ARObjectAnchor]) {
        guard let arView else { return }

        for objectAnchor in objectAnchors {
            addObjectEntityIfNeeded(for: objectAnchor, in: arView)
        }

        if let frame = arView.session.currentFrame {
            refreshTrackingState(using: frame)
        }
    }

    private func handleObjectAnchorsUpdated() {
        guard let arView, let frame = arView.session.currentFrame else { return }
        refreshTrackingState(using: frame)
    }

    private func handleObjectAnchorRemovals(_ removedObjectAnchors: [ARObjectAnchor]) {
        guard let arView else { return }

        for objectAnchor in removedObjectAnchors {
            let id = objectAnchor.identifier
            if let entity = objectEntities.removeValue(forKey: id) {
                arView.scene.removeAnchor(entity)
            }
        }

        if objectEntities.isEmpty {
            state = ObjectDetectionState(
                statusText: searchingStatusText,
                isDetected: false,
                isReferenceObjectLoaded: state.isReferenceObjectLoaded,
                referenceModel: state.referenceModel,
                detectedObject: nil
            )
        }
    }

    private func refreshTrackingState(using frame: ARFrame) {
        guard let arView else { return }

        let viewportSize = arView.bounds.size
        guard viewportSize.width > 0, viewportSize.height > 0 else { return }

        let orientation = ObjectTrackingHeuristic.interfaceOrientation(for: arView)

        for (id, entity) in objectEntities {
            guard let anchor = frame.anchors.first(where: { $0.identifier == id }) as? ARObjectAnchor else {
                entity.isEnabled = false
                continue
            }

            let isTracked = ObjectTrackingHeuristic.isAnchorVisible(
                anchor,
                camera: frame.camera,
                orientation: orientation,
                viewportSize: viewportSize
            )

            entity.isEnabled = isTracked
            updateState(with: anchor, isTracked: isTracked)
        }
    }

    private func addObjectEntityIfNeeded(for objectAnchor: ARObjectAnchor, in arView: ARView) {
        guard objectEntities[objectAnchor.identifier] == nil else { return }

        let referenceObject = objectAnchor.referenceObject
        let extent = referenceObject.extent
        let center = referenceObject.center

        let fillMesh = MeshResource.generateBox(
            width: extent.x,
            height: extent.y,
            depth: extent.z
        )
        var fillMaterial = UnlitMaterial()
        fillMaterial.color = .init(tint: UIColor.systemOrange.withAlphaComponent(0.28))

        let fill = ModelEntity(mesh: fillMesh, materials: [fillMaterial])
        fill.position = center

        let originAxes = ObjectAxisFactory.makeOriginAxes(extent: extent)

        let anchorEntity = AnchorEntity(anchor: objectAnchor)
        anchorEntity.isEnabled = false
        anchorEntity.addChild(fill)
        anchorEntity.addChild(originAxes)
        arView.scene.addAnchor(anchorEntity)
        objectEntities[objectAnchor.identifier] = anchorEntity
    }

    private func updateState(with objectAnchor: ARObjectAnchor, isTracked: Bool) {
        let referenceObject = objectAnchor.referenceObject
        let name = referenceObject.name ?? PlaygroundReferenceObject.resourceName

        state = ObjectDetectionState(
            statusText: isTracked
                ? "Playground object tracked"
                : "Object lost — point camera back at the playground object",
            isDetected: true,
            isReferenceObjectLoaded: true,
            referenceModel: state.referenceModel,
            detectedObject: DetectedObjectInfo(
                id: objectAnchor.identifier,
                name: name,
                transform: objectAnchor.transform,
                center: referenceObject.center,
                extent: referenceObject.extent,
                isTracked: isTracked
            )
        )
    }

    private func clearVisualization() {
        guard let arView else {
            objectEntities.removeAll()
            return
        }

        for entity in objectEntities.values {
            arView.scene.removeAnchor(entity)
        }
        objectEntities.removeAll()
    }
}

// MARK: - ARSessionDelegate

extension ObjectDetectionService: ARSessionDelegate {

    func session(_ session: ARSession, didAdd anchors: [ARAnchor]) {
        let objectAnchors = anchors.compactMap { $0 as? ARObjectAnchor }
        guard !objectAnchors.isEmpty else { return }

        MainThread.perform {
            self.handleObjectAnchorsAdded(objectAnchors)
        }
    }

    func session(_ session: ARSession, didUpdate anchors: [ARAnchor]) {
        let objectAnchors = anchors.compactMap { $0 as? ARObjectAnchor }
        guard !objectAnchors.isEmpty else { return }

        MainThread.perform {
            self.handleObjectAnchorsUpdated()
        }
    }

    func session(_ session: ARSession, didUpdate frame: ARFrame) {
        guard !objectEntities.isEmpty else { return }

        MainThread.perform {
            self.refreshTrackingState(using: frame)
        }
    }

    func session(_ session: ARSession, didRemove anchors: [ARAnchor]) {
        let removedObjectAnchors = anchors.compactMap { $0 as? ARObjectAnchor }
        guard !removedObjectAnchors.isEmpty else { return }

        MainThread.perform {
            self.handleObjectAnchorRemovals(removedObjectAnchors)
        }
    }

    func session(_ session: ARSession, didFailWithError error: Error) {
        MainThread.perform {
            self.state = ObjectDetectionState(
                statusText: "Object detection failed: \(error.localizedDescription)",
                isDetected: false,
                isReferenceObjectLoaded: self.referenceObject != nil,
                referenceModel: self.state.referenceModel,
                detectedObject: nil
            )
        }
    }

    func sessionWasInterrupted(_ session: ARSession) {
        MainThread.perform {
            self.state = ObjectDetectionState(
                statusText: "AR session interrupted",
                isDetected: false,
                isReferenceObjectLoaded: self.referenceObject != nil,
                referenceModel: self.state.referenceModel,
                detectedObject: nil
            )
        }
    }

    func sessionInterruptionEnded(_ session: ARSession) {
        MainThread.perform {
            if self.objectEntities.isEmpty {
                self.state = ObjectDetectionState(
                    statusText: self.searchingStatusText,
                    isDetected: false,
                    isReferenceObjectLoaded: self.referenceObject != nil,
                    referenceModel: self.state.referenceModel,
                    detectedObject: nil
                )
            }
        }
    }
}
