//
//  ImageDetectionService.swift
//  FloorDetection
//
//  Detects the playground reference image and visualizes it in the AR scene.
//

import ARKit
import Observation
import RealityKit
import UIKit

@Observable
final class ImageDetectionService: NSObject {

    private(set) var state = ImageDetectionState.searching

    private weak var arView: ARView?
    private var imageEntities: [UUID: AnchorEntity] = [:]
    private var previewTexture: TextureResource?

    // MARK: - Lifecycle

    func bind(arView: ARView) {
        self.arView = arView
        configureReferenceImage()
        loadPreviewTexture()
    }

    func unbind() {
        clearVisualization()
        previewTexture = nil
        state = .searching
        arView = nil
    }

    static func referenceImages() -> Set<ARReferenceImage> {
        guard let referenceImage = PlaygroundReferenceImage.load() else {
            return []
        }
        return [referenceImage]
    }

    // MARK: - Reference image setup

    private func configureReferenceImage() {
        guard let referenceImage = PlaygroundReferenceImage.load() else {
            state = ImageDetectionState(
                statusText: "playground.png not found in app bundle",
                isDetected: false,
                isReferenceImageLoaded: false,
                detectedImage: nil
            )
            return
        }

        PlaygroundReferenceImage.validate(referenceImage) { [weak self] error in
            MainThread.perform {
                guard let self else { return }

                if let error {
                    self.state = ImageDetectionState(
                        statusText: "Invalid reference image: \(error.localizedDescription)",
                        isDetected: false,
                        isReferenceImageLoaded: false,
                        detectedImage: nil
                    )
                    return
                }

                self.state = ImageDetectionState(
                    statusText: String(
                        format: "Point camera at playground.png (%.0f cm wide)",
                        PlaygroundReferenceImage.physicalWidthMeters * 100
                    ),
                    isDetected: false,
                    isReferenceImageLoaded: true,
                    detectedImage: nil
                )
            }
        }
    }

    private func loadPreviewTexture() {
        guard let image = PlaygroundReferenceImage.loadUIImage(),
              let cgImage = image.cgImage else {
            return
        }

        previewTexture = try? TextureResource.generate(
            from: cgImage,
            options: .init(semantic: .color)
        )
    }

    // MARK: - Visualization

    private func handleImageAnchors(_ imageAnchors: [ARImageAnchor]) {
        guard let arView else { return }

        for imageAnchor in imageAnchors {
            let isTracked = imageAnchor.isTracked
            upsertImageEntity(for: imageAnchor, in: arView)
            imageEntities[imageAnchor.identifier]?.isEnabled = isTracked
            updateState(with: imageAnchor, isTracked: isTracked)
        }
    }

    private func handleImageAnchorRemovals(_ removedImageAnchors: [ARImageAnchor]) {
        guard let arView else { return }

        for imageAnchor in removedImageAnchors {
            let id = imageAnchor.identifier
            if let entity = imageEntities.removeValue(forKey: id) {
                arView.scene.removeAnchor(entity)
            }
        }

        if imageEntities.isEmpty {
            state = ImageDetectionState(
                statusText: String(
                    format: "Point camera at playground.png (%.0f cm wide)",
                    PlaygroundReferenceImage.physicalWidthMeters * 100
                ),
                isDetected: false,
                isReferenceImageLoaded: state.isReferenceImageLoaded,
                detectedImage: nil
            )
        }
    }

    private func upsertImageEntity(for imageAnchor: ARImageAnchor, in arView: ARView) {
        let physicalSize = imageAnchor.referenceImage.physicalSize
        let width = Float(physicalSize.width)
        let height = Float(physicalSize.height)
        let mesh = MeshResource.generatePlane(width: width, depth: height)

        var material = UnlitMaterial()
        if let previewTexture {
            material.color = .init(
                tint: UIColor.white.withAlphaComponent(0.92),
                texture: .init(previewTexture)
            )
        } else {
            material.color = .init(tint: UIColor.systemPink.withAlphaComponent(0.85))
        }

        if let existingAnchor = imageEntities[imageAnchor.identifier] {
            existingAnchor.transform = Transform(matrix: imageAnchor.transform)
            existingAnchor.isEnabled = imageAnchor.isTracked

            if let model = existingAnchor.children.first as? ModelEntity {
                model.model = ModelComponent(mesh: mesh, materials: [material])
            }
            return
        }

        let model = ModelEntity(mesh: mesh, materials: [material])
        model.addChild(makeBorderEntity(width: width, height: height))

        let anchorEntity = AnchorEntity(world: imageAnchor.transform)
        anchorEntity.addChild(model)
        anchorEntity.isEnabled = imageAnchor.isTracked
        arView.scene.addAnchor(anchorEntity)
        imageEntities[imageAnchor.identifier] = anchorEntity
    }

    private func makeBorderEntity(width: Float, height: Float) -> ModelEntity {
        let lineWidth: Float = 0.006
        let borderMesh = MeshResource.generatePlane(
            width: width + lineWidth * 2,
            depth: height + lineWidth * 2
        )

        var borderMaterial = UnlitMaterial()
        borderMaterial.color = .init(tint: UIColor.systemYellow)

        let border = ModelEntity(mesh: borderMesh, materials: [borderMaterial])
        border.position.y = 0.001
        return border
    }

    private func updateState(with imageAnchor: ARImageAnchor, isTracked: Bool) {
        let size = imageAnchor.referenceImage.physicalSize
        let name = imageAnchor.referenceImage.name ?? PlaygroundReferenceImage.resourceName

        state = ImageDetectionState(
            statusText: isTracked
                ? "Playground marker tracked"
                : "Playground marker found (limited tracking)",
            isDetected: true,
            isReferenceImageLoaded: true,
            detectedImage: DetectedImageInfo(
                id: imageAnchor.identifier,
                name: name,
                transform: imageAnchor.transform,
                width: Float(size.width),
                height: Float(size.height),
                isTracked: isTracked
            )
        )
    }

    private func clearVisualization() {
        guard let arView else {
            imageEntities.removeAll()
            return
        }

        for entity in imageEntities.values {
            arView.scene.removeAnchor(entity)
        }
        imageEntities.removeAll()
    }
}

// MARK: - ARSessionDelegate

extension ImageDetectionService: ARSessionDelegate {

    func session(_ session: ARSession, didAdd anchors: [ARAnchor]) {
        let imageAnchors = anchors.compactMap { $0 as? ARImageAnchor }
        guard !imageAnchors.isEmpty else { return }

        MainThread.perform {
            self.handleImageAnchors(imageAnchors)
        }
    }

    func session(_ session: ARSession, didUpdate anchors: [ARAnchor]) {
        let imageAnchors = anchors.compactMap { $0 as? ARImageAnchor }
        guard !imageAnchors.isEmpty else { return }

        MainThread.perform {
            self.handleImageAnchors(imageAnchors)
        }
    }

    func session(_ session: ARSession, didRemove anchors: [ARAnchor]) {
        let removedImageAnchors = anchors.compactMap { $0 as? ARImageAnchor }
        guard !removedImageAnchors.isEmpty else { return }

        MainThread.perform {
            self.handleImageAnchorRemovals(removedImageAnchors)
        }
    }
}
