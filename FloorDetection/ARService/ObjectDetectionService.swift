//
//  ObjectDetectionService.swift
//  FloorDetection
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
    private var objectEntities: [UUID: AnchorEntity] = [:]

    // MARK: - Lifecycle

    func bind(arView: ARView) {
        self.arView = arView
        configureReferenceObject()
    }

    func unbind() {
        clearVisualization()
        state = .searching
        arView = nil
    }

    static func referenceObjects() -> Set<ARReferenceObject> {
        guard let referenceObject = try? PlaygroundReferenceObject.load() else {
            return []
        }
        return [referenceObject]
    }

    // MARK: - Reference object setup

    private func configureReferenceObject() {
        do {
            _ = try PlaygroundReferenceObject.load()
            state = ObjectDetectionState(
                statusText: "Point camera at the scanned playground object",
                isDetected: false,
                isReferenceObjectLoaded: true,
                detectedObject: nil
            )
        } catch {
            state = ObjectDetectionState(
                statusText: error.localizedDescription,
                isDetected: false,
                isReferenceObjectLoaded: false,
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
            updateState(with: objectAnchor)
        }
    }

    private func handleObjectAnchorsUpdated(_ objectAnchors: [ARObjectAnchor]) {
        for objectAnchor in objectAnchors {
            updateState(with: objectAnchor)
        }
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
                detectedObject: nil
            )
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

        // Bind to the live ARKit anchor so RealityKit tracks pose updates automatically.
        let anchorEntity = AnchorEntity(anchor: objectAnchor)
        anchorEntity.addChild(fill)
        anchorEntity.addChild(originAxes)
        arView.scene.addAnchor(anchorEntity)
        objectEntities[objectAnchor.identifier] = anchorEntity
    }

    private func updateState(with objectAnchor: ARObjectAnchor) {
        let referenceObject = objectAnchor.referenceObject
        let name = referenceObject.name ?? PlaygroundReferenceObject.resourceName

        state = ObjectDetectionState(
            statusText: "Playground object tracked",
            isDetected: true,
            isReferenceObjectLoaded: true,
            detectedObject: DetectedObjectInfo(
                id: objectAnchor.identifier,
                name: name,
                transform: objectAnchor.transform,
                extent: referenceObject.extent,
                isTracked: true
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
            self.handleObjectAnchorsUpdated(objectAnchors)
        }
    }

    func session(_ session: ARSession, didRemove anchors: [ARAnchor]) {
        let removedObjectAnchors = anchors.compactMap { $0 as? ARObjectAnchor }
        guard !removedObjectAnchors.isEmpty else { return }

        MainThread.perform {
            self.handleObjectAnchorRemovals(removedObjectAnchors)
        }
    }
}
