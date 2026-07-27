//
//  ScreenDetectionService.swift
//  RoomReconstruction
//
//  Detects the AprilTag on an external display and estimates display size via ARKit auto scale.
//

import ARKit
import Observation
import RealityKit
import UIKit

@Observable
final class ScreenDetectionService: NSObject {

    private(set) var state = ScreenDetectionState.searching

    private weak var arView: ARView?
    private var referenceImage: ARReferenceImage?
    private var displayEntities: [UUID: AnchorEntity] = [:]
    private var displayExtents: [UUID: SIMD2<Float>] = [:]
    private var registerScenePresented = false
    var aprilTagDetectionEnabled = true

    var detectionImages: Set<ARReferenceImage> {
        guard aprilTagDetectionEnabled, let referenceImage else { return [] }
        return [referenceImage]
    }

    // MARK: - Lifecycle

    func bind(arView: ARView) {
        self.arView = arView
        loadReferenceImageIfNeeded()
    }

    func unbind() {
        clearVisualization()
        registerScenePresented = false
        state = .searching
        arView = nil
    }

    func applyLoaded(_ snapshot: ScreenSnapshot) {
        clearVisualization()

        guard snapshot.detected,
              let transformArray = snapshot.transform,
              let transform = DetectionSnapshotBuilder.matrix(from: transformArray),
              let width = snapshot.width,
              let height = snapshot.height
        else {
            state = ScreenDetectionState(
                statusText: snapshot.detected ? "Display pose unavailable in saved map" : searchingStatusText,
                isDetected: false,
                isReferenceImageLoaded: state.isReferenceImageLoaded,
                seedPhysicalWidth: state.seedPhysicalWidth,
                detectedScreen: nil,
                isHeld: snapshot.held ?? false
            )
            refreshHeldStatus()
            return
        }

        let seedWidth = state.seedPhysicalWidth ?? Float(AprilTagReferenceImage.physicalWidth)
        let scaleFactor = seedWidth > 0 ? height / seedWidth : 1
        let estimate = DisplayScaleEstimate(
            measuredTagSizeM: height,
            displayWidthM: width,
            displayHeightM: height,
            displayDiagonalM: sqrt(width * width + height * height),
            scaleFactor: scaleFactor
        )
        let loadedID = Self.loadedVisualizationID

        state = ScreenDetectionState(
            statusText: "Display loaded from saved map",
            isDetected: true,
            isReferenceImageLoaded: state.isReferenceImageLoaded,
            seedPhysicalWidth: seedWidth,
            detectedScreen: DetectedScreenInfo(
                id: loadedID,
                transform: transform,
                displaySize: SIMD2(width, height),
                isTracked: snapshot.tracked ?? false,
                scaleEstimate: estimate
            ),
            isHeld: snapshot.held ?? false
        )
        refreshHeldStatus()
        installLoadedVisualization(transform: transform, estimate: estimate, id: loadedID)
    }

    func setRegisterScenePresented(_ presented: Bool) {
        registerScenePresented = presented
        refreshHeldStatus()
    }

    private var acceptsScreenUpdates: Bool {
        registerScenePresented
    }

    private func refreshHeldStatus() {
        let held = !registerScenePresented && state.detectedScreen != nil
        guard state.isHeld != held else { return }

        state.isHeld = held
        if held {
            state.statusText = "Display estimate held — register scene inactive"
        }
    }

    // MARK: - Reference image setup

    private func loadReferenceImageIfNeeded() {
        do {
            referenceImage = try AprilTagReferenceImage.load()
            let seedWidth = Float(AprilTagReferenceImage.physicalWidth)
            state = ScreenDetectionState(
                statusText: searchingStatusText,
                isDetected: false,
                isReferenceImageLoaded: true,
                seedPhysicalWidth: seedWidth,
                detectedScreen: nil
            )
        } catch {
            referenceImage = nil
            state = ScreenDetectionState(
                statusText: error.localizedDescription,
                isDetected: false,
                isReferenceImageLoaded: false,
                seedPhysicalWidth: nil,
                detectedScreen: nil
            )
        }
    }

    private var searchingStatusText: String {
        state.isReferenceImageLoaded
            ? "Point camera at the external display AprilTag"
            : state.statusText
    }

    private static let loadedVisualizationID = UUID(uuidString: "F0000002-0000-4000-8000-000000000001")!

    private func installLoadedVisualization(
        transform: simd_float4x4,
        estimate: DisplayScaleEstimate,
        id: UUID
    ) {
        guard let arView else { return }

        let anchorEntity = AnchorEntity(world: transform)
        anchorEntity.addChild(makeDisplayBorder(estimate: estimate))
        arView.scene.addAnchor(anchorEntity)
        displayEntities[id] = anchorEntity
        displayExtents[id] = SIMD2(estimate.displayWidthM, estimate.displayHeightM)
    }

    // MARK: - Visualization

    private func handleImageAnchorsAdded(_ imageAnchors: [ARImageAnchor]) {
        guard aprilTagDetectionEnabled, acceptsScreenUpdates, let arView else { return }

        removeLoadedVisualization()
        for imageAnchor in imageAnchors {
            addDisplayEntityIfNeeded(for: imageAnchor, in: arView)
            updateState(with: imageAnchor)
        }
    }

    private func handleImageAnchorsUpdated(_ imageAnchors: [ARImageAnchor]) {
        guard aprilTagDetectionEnabled, acceptsScreenUpdates else { return }

        for imageAnchor in imageAnchors {
            updateDisplayEntityIfNeeded(for: imageAnchor)
            updateState(with: imageAnchor)
        }
    }

    private func handleImageAnchorRemovals(_ removedImageAnchors: [ARImageAnchor]) {
        guard aprilTagDetectionEnabled, acceptsScreenUpdates, let arView else { return }

        for imageAnchor in removedImageAnchors {
            let id = imageAnchor.identifier
            displayExtents.removeValue(forKey: id)
            if let entity = displayEntities.removeValue(forKey: id) {
                arView.scene.removeAnchor(entity)
            }
        }

        if displayEntities.isEmpty {
            state = ScreenDetectionState(
                statusText: searchingStatusText,
                isDetected: false,
                isReferenceImageLoaded: state.isReferenceImageLoaded,
                seedPhysicalWidth: state.seedPhysicalWidth,
                detectedScreen: nil
            )
        }
    }

    private func addDisplayEntityIfNeeded(for imageAnchor: ARImageAnchor, in arView: ARView) {
        guard displayEntities[imageAnchor.identifier] == nil else { return }
        guard let estimate = scaleEstimate(for: imageAnchor) else { return }

        let anchorEntity = AnchorEntity(anchor: imageAnchor)
        anchorEntity.addChild(makeDisplayBorder(estimate: estimate))
        arView.scene.addAnchor(anchorEntity)
        displayEntities[imageAnchor.identifier] = anchorEntity
        displayExtents[imageAnchor.identifier] = SIMD2(estimate.displayWidthM, estimate.displayHeightM)
    }

    private func removeLoadedVisualization() {
        guard let entity = displayEntities.removeValue(forKey: Self.loadedVisualizationID) else { return }
        arView?.scene.removeAnchor(entity)
        displayExtents.removeValue(forKey: Self.loadedVisualizationID)
    }

    private func updateDisplayEntityIfNeeded(for imageAnchor: ARImageAnchor) {
        guard let anchorEntity = displayEntities[imageAnchor.identifier],
              let estimate = scaleEstimate(for: imageAnchor)
        else { return }

        let size = SIMD2(estimate.displayWidthM, estimate.displayHeightM)
        guard displayExtents[imageAnchor.identifier] != size else { return }

        anchorEntity.children.removeAll()
        anchorEntity.addChild(makeDisplayBorder(estimate: estimate))
        displayExtents[imageAnchor.identifier] = size
    }

    /// ARImageAnchor local space: image lies in the XZ plane; +Y is the surface normal.
    private func makeDisplayBorder(estimate: DisplayScaleEstimate) -> Entity {
        ObjectBoundingBoxFactory.makeWireframeBox(
            center: .zero,
            extent: SIMD3(estimate.displayWidthM, 0.002, estimate.displayHeightM),
            color: .systemTeal
        )
    }

    private func scaleEstimate(for imageAnchor: ARImageAnchor) -> DisplayScaleEstimate? {
        guard let seedPhysicalWidth = state.seedPhysicalWidth else { return nil }
        let scaleFactor = Float(imageAnchor.estimatedScaleFactor)
        guard scaleFactor > 0 else { return nil }
        return DisplayScaleEstimator.estimate(
            seedPhysicalWidth: seedPhysicalWidth,
            estimatedScaleFactor: scaleFactor
        )
    }

    private func updateState(with imageAnchor: ARImageAnchor) {
        guard let estimate = scaleEstimate(for: imageAnchor) else { return }

        state = ScreenDetectionState(
            statusText: imageAnchor.isTracked
                ? "External display tracked"
                : "Display lost — point camera back at the AprilTag",
            isDetected: true,
            isReferenceImageLoaded: true,
            seedPhysicalWidth: state.seedPhysicalWidth,
            detectedScreen: DetectedScreenInfo(
                id: imageAnchor.identifier,
                transform: imageAnchor.transform,
                displaySize: SIMD2(estimate.displayWidthM, estimate.displayHeightM),
                isTracked: imageAnchor.isTracked,
                scaleEstimate: estimate
            ),
            isHeld: false
        )
        refreshHeldStatus()
    }

    private func clearVisualization() {
        guard let arView else {
            displayEntities.removeAll()
            displayExtents.removeAll()
            return
        }

        for entity in displayEntities.values {
            arView.scene.removeAnchor(entity)
        }
        displayEntities.removeAll()
        displayExtents.removeAll()
    }
}

// MARK: - ARSessionDelegate

extension ScreenDetectionService: ARSessionDelegate {

    func session(_ session: ARSession, didAdd anchors: [ARAnchor]) {
        let imageAnchors = anchors.compactMap { $0 as? ARImageAnchor }
        guard !imageAnchors.isEmpty else { return }

        MainThread.perform {
            self.handleImageAnchorsAdded(imageAnchors)
        }
    }

    func session(_ session: ARSession, didUpdate anchors: [ARAnchor]) {
        let imageAnchors = anchors.compactMap { $0 as? ARImageAnchor }
        guard !imageAnchors.isEmpty else { return }

        MainThread.perform {
            self.handleImageAnchorsUpdated(imageAnchors)
        }
    }

    func session(_ session: ARSession, didRemove anchors: [ARAnchor]) {
        let removedImageAnchors = anchors.compactMap { $0 as? ARImageAnchor }
        guard !removedImageAnchors.isEmpty else { return }

        MainThread.perform {
            self.handleImageAnchorRemovals(removedImageAnchors)
        }
    }

    func session(_ session: ARSession, didFailWithError error: Error) {
        MainThread.perform {
            self.state = ScreenDetectionState(
                statusText: "Screen detection failed: \(error.localizedDescription)",
                isDetected: false,
                isReferenceImageLoaded: self.referenceImage != nil,
                seedPhysicalWidth: self.state.seedPhysicalWidth,
                detectedScreen: nil
            )
        }
    }

    func sessionWasInterrupted(_ session: ARSession) {
        MainThread.perform {
            self.state = ScreenDetectionState(
                statusText: "AR session interrupted",
                isDetected: false,
                isReferenceImageLoaded: self.referenceImage != nil,
                seedPhysicalWidth: self.state.seedPhysicalWidth,
                detectedScreen: nil
            )
        }
    }

    func sessionInterruptionEnded(_ session: ARSession) {
        MainThread.perform {
            if self.displayEntities.isEmpty {
                self.state = ScreenDetectionState(
                    statusText: self.searchingStatusText,
                    isDetected: false,
                    isReferenceImageLoaded: self.referenceImage != nil,
                    seedPhysicalWidth: self.state.seedPhysicalWidth,
                    detectedScreen: nil
                )
            }
        }
    }
}
