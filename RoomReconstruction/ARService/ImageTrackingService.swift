//
//  ImageTrackingService.swift
//  RoomReconstruction
//
//  Detects the bundled Nex logo reference image and visualizes it in the AR scene.
//

import ARKit
import Observation
import RealityKit
import UIKit

@Observable
final class ImageTrackingService: NSObject {

    private(set) var state = ImageTrackingState.searching

    private weak var arView: ARView?
    private var referenceImage: ARReferenceImage?
    private var imageEntities: [UUID: AnchorEntity] = [:]
    private var imageBorderSizes: [UUID: SIMD2<Float>] = [:]

    var detectionImages: Set<ARReferenceImage> {
        guard let referenceImage else { return [] }
        return [referenceImage]
    }

    // MARK: - Lifecycle

    func bind(arView: ARView) {
        self.arView = arView
        loadReferenceImageIfNeeded()
    }

    func unbind() {
        clearVisualization()
        state = .searching
        arView = nil
    }

    // MARK: - Reference image setup

    private func loadReferenceImageIfNeeded() {
        do {
            referenceImage = try NexLogoReferenceImage.load()
            let physicalSize = referenceImage!.physicalSize
            state = ImageTrackingState(
                statusText: "Point camera at the Nex logo image",
                isDetected: false,
                isReferenceImageLoaded: true,
                referencePhysicalSize: SIMD2(Float(physicalSize.width), Float(physicalSize.height)),
                detectedImage: nil
            )
        } catch {
            referenceImage = nil
            state = ImageTrackingState(
                statusText: error.localizedDescription,
                isDetected: false,
                isReferenceImageLoaded: false,
                referencePhysicalSize: nil,
                detectedImage: nil
            )
        }
    }

    private var searchingStatusText: String {
        state.isReferenceImageLoaded
            ? "Point camera at the Nex logo image"
            : state.statusText
    }

    // MARK: - Visualization

    private func handleImageAnchorsAdded(_ imageAnchors: [ARImageAnchor]) {
        guard let arView else { return }

        for imageAnchor in imageAnchors {
            addImageEntityIfNeeded(for: imageAnchor, in: arView)
            updateState(with: imageAnchor)
        }
    }

    private func handleImageAnchorsUpdated(_ imageAnchors: [ARImageAnchor]) {
        for imageAnchor in imageAnchors {
            updateImageEntityIfNeeded(for: imageAnchor)
            updateState(with: imageAnchor)
        }
    }

    private func handleImageAnchorRemovals(_ removedImageAnchors: [ARImageAnchor]) {
        guard let arView else { return }

        for imageAnchor in removedImageAnchors {
            let id = imageAnchor.identifier
            imageBorderSizes.removeValue(forKey: id)
            if let entity = imageEntities.removeValue(forKey: id) {
                arView.scene.removeAnchor(entity)
            }
        }

        if imageEntities.isEmpty {
            state = ImageTrackingState(
                statusText: searchingStatusText,
                isDetected: false,
                isReferenceImageLoaded: state.isReferenceImageLoaded,
                referencePhysicalSize: state.referencePhysicalSize,
                detectedImage: nil
            )
        }
    }

    private func addImageEntityIfNeeded(for imageAnchor: ARImageAnchor, in arView: ARView) {
        guard imageEntities[imageAnchor.identifier] == nil else { return }

        let anchorEntity = AnchorEntity(anchor: imageAnchor)
        anchorEntity.addChild(makeImageBorder(for: imageAnchor))
        arView.scene.addAnchor(anchorEntity)
        imageEntities[imageAnchor.identifier] = anchorEntity
        imageBorderSizes[imageAnchor.identifier] = SIMD2(
            Float(imageAnchor.referenceImage.physicalSize.width),
            Float(imageAnchor.referenceImage.physicalSize.height)
        )
    }

    private func updateImageEntityIfNeeded(for imageAnchor: ARImageAnchor) {
        guard let anchorEntity = imageEntities[imageAnchor.identifier] else { return }

        let physicalSize = imageAnchor.referenceImage.physicalSize
        let size = SIMD2(Float(physicalSize.width), Float(physicalSize.height))
        guard imageBorderSizes[imageAnchor.identifier] != size else { return }

        anchorEntity.children.removeAll()
        anchorEntity.addChild(makeImageBorder(for: imageAnchor))
        imageBorderSizes[imageAnchor.identifier] = size
    }

    /// ARImageAnchor local space: image lies in the XZ plane; +Y is the surface normal.
    private func makeImageBorder(for imageAnchor: ARImageAnchor) -> Entity {
        let physicalSize = imageAnchor.referenceImage.physicalSize
        let width = Float(physicalSize.width)
        let height = Float(physicalSize.height)

        return ObjectBoundingBoxFactory.makeWireframeBox(
            center: .zero,
            extent: SIMD3(width, 0.002, height),
            color: .systemPurple
        )
    }

    private func updateState(with imageAnchor: ARImageAnchor) {
        let name = imageAnchor.referenceImage.name ?? NexLogoReferenceImage.resourceName
        let physicalSize = imageAnchor.referenceImage.physicalSize

        state = ImageTrackingState(
            statusText: imageAnchor.isTracked
                ? "Nex logo image tracked"
                : "Image lost — point camera back at the Nex logo",
            isDetected: true,
            isReferenceImageLoaded: true,
            referencePhysicalSize: state.referencePhysicalSize,
            detectedImage: DetectedImageInfo(
                id: imageAnchor.identifier,
                name: name,
                transform: imageAnchor.transform,
                physicalSize: SIMD2(Float(physicalSize.width), Float(physicalSize.height)),
                isTracked: imageAnchor.isTracked
            )
        )
    }

    private func clearVisualization() {
        guard let arView else {
            imageEntities.removeAll()
            imageBorderSizes.removeAll()
            return
        }

        for entity in imageEntities.values {
            arView.scene.removeAnchor(entity)
        }
        imageEntities.removeAll()
        imageBorderSizes.removeAll()
    }
}

// MARK: - ARSessionDelegate

extension ImageTrackingService: ARSessionDelegate {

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
            self.state = ImageTrackingState(
                statusText: "Image tracking failed: \(error.localizedDescription)",
                isDetected: false,
                isReferenceImageLoaded: self.referenceImage != nil,
                referencePhysicalSize: self.state.referencePhysicalSize,
                detectedImage: nil
            )
        }
    }

    func sessionWasInterrupted(_ session: ARSession) {
        MainThread.perform {
            self.state = ImageTrackingState(
                statusText: "AR session interrupted",
                isDetected: false,
                isReferenceImageLoaded: self.referenceImage != nil,
                referencePhysicalSize: self.state.referencePhysicalSize,
                detectedImage: nil
            )
        }
    }

    func sessionInterruptionEnded(_ session: ARSession) {
        MainThread.perform {
            if self.imageEntities.isEmpty {
                self.state = ImageTrackingState(
                    statusText: self.searchingStatusText,
                    isDetected: false,
                    isReferenceImageLoaded: self.referenceImage != nil,
                    referencePhysicalSize: self.state.referencePhysicalSize,
                    detectedImage: nil
                )
            }
        }
    }
}
