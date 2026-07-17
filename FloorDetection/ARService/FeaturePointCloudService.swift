//
//  FeaturePointCloudService.swift
//  FloorDetection
//
//  Visualizes sparse ARKit feature points:
//  - ARFrame.rawFeaturePoints (blue)
//  - ARWorldMap.rawFeaturePoints (white)
//

import ARKit
import Observation
import RealityKit
import UIKit

@Observable
final class FeaturePointCloudService: NSObject {

    var showFrameFeaturePoints = true
    var showWorldMapFeaturePoints = true

    private(set) var framePointCount = 0
    private(set) var worldMapPointCount = 0
    private(set) var worldMappingStatus: ARFrame.WorldMappingStatus = .notAvailable

    private weak var arView: ARView?
    private weak var session: ARSession?

    private var framePointsAnchor: AnchorEntity?
    private var framePointsModel: ModelEntity?
    private var worldMapPointsAnchor: AnchorEntity?
    private var worldMapPointsModel: ModelEntity?

    private var lastWorldMapFetchTime: TimeInterval = 0
    private let worldMapFetchInterval: TimeInterval = 2.0

    // MARK: - Lifecycle

    func bind(arView: ARView, session: ARSession) {
        self.arView = arView
        self.session = session
        installSceneNodes(in: arView)
    }

    func unbind() {
        removeSceneNodes()
        framePointCount = 0
        worldMapPointCount = 0
        worldMappingStatus = .notAvailable
        lastWorldMapFetchTime = 0
        arView = nil
        session = nil
    }

    // MARK: - Scene setup

    private func installSceneNodes(in arView: ARView) {
        let frameAnchor = AnchorEntity(world: .zero)
        let frameModel = makePointModel(color: UIColor.systemBlue.withAlphaComponent(0.9))
        frameAnchor.addChild(frameModel)
        arView.scene.addAnchor(frameAnchor)

        let worldMapAnchor = AnchorEntity(world: .zero)
        let worldMapModel = makePointModel(color: UIColor.white.withAlphaComponent(0.95))
        worldMapAnchor.addChild(worldMapModel)
        arView.scene.addAnchor(worldMapAnchor)

        framePointsAnchor = frameAnchor
        framePointsModel = frameModel
        worldMapPointsAnchor = worldMapAnchor
        worldMapPointsModel = worldMapModel

        frameModel.isEnabled = showFrameFeaturePoints
        worldMapModel.isEnabled = showWorldMapFeaturePoints
    }

    private func removeSceneNodes() {
        guard let arView else {
            framePointsAnchor = nil
            framePointsModel = nil
            worldMapPointsAnchor = nil
            worldMapPointsModel = nil
            return
        }

        if let framePointsAnchor {
            arView.scene.removeAnchor(framePointsAnchor)
        }
        if let worldMapPointsAnchor {
            arView.scene.removeAnchor(worldMapPointsAnchor)
        }

        framePointsAnchor = nil
        framePointsModel = nil
        worldMapPointsAnchor = nil
        worldMapPointsModel = nil
    }

    private func makePointModel(color: UIColor) -> ModelEntity {
        let emptyMesh = MeshResource.generateSphere(radius: 0.001)
        var material = UnlitMaterial()
        material.color = .init(tint: color)
        let model = ModelEntity(mesh: emptyMesh, materials: [material])
        model.isEnabled = false
        return model
    }

    // MARK: - Updates

    private func updateFrameFeaturePoints(from frame: ARFrame) {
        framePointsModel?.isEnabled = showFrameFeaturePoints

        guard showFrameFeaturePoints,
              let pointCloud = frame.rawFeaturePoints,
              let framePointsModel else {
            framePointCount = 0
            return
        }

        let positions = pointCloud.points
        framePointCount = positions.count

        guard let mesh = PointCloudMeshFactory.mesh(from: positions) else {
            framePointsModel.isEnabled = false
            return
        }

        framePointsModel.model = ModelComponent(mesh: mesh, materials: framePointsModel.model?.materials ?? [])
        framePointsModel.isEnabled = !positions.isEmpty
    }

    private func fetchWorldMapFeaturePoints(session: ARSession) {
        session.getCurrentWorldMap { [weak self] worldMap, error in
            guard let self else { return }

            DispatchQueue.main.async {
                guard error == nil, let worldMap else {
                    return
                }

                self.updateWorldMapFeaturePoints(worldMap.rawFeaturePoints)
            }
        }
    }

    private func updateWorldMapFeaturePoints(_ pointCloud: ARPointCloud) {
        worldMapPointsModel?.isEnabled = showWorldMapFeaturePoints

        guard showWorldMapFeaturePoints,
              let worldMapPointsModel else {
            worldMapPointCount = 0
            return
        }

        let positions = pointCloud.points
        worldMapPointCount = positions.count

        guard let mesh = PointCloudMeshFactory.mesh(from: positions) else {
            worldMapPointsModel.isEnabled = false
            return
        }

        worldMapPointsModel.model = ModelComponent(mesh: mesh, materials: worldMapPointsModel.model?.materials ?? [])
        worldMapPointsModel.isEnabled = !positions.isEmpty
    }

    private func maybeFetchWorldMapFeaturePoints(for frame: ARFrame, session: ARSession) {
        guard showWorldMapFeaturePoints else { return }

        let mappingStatus = frame.worldMappingStatus
        guard mappingStatus == .extending || mappingStatus == .mapped else { return }

        let elapsed = frame.timestamp - lastWorldMapFetchTime
        guard elapsed >= worldMapFetchInterval else { return }

        lastWorldMapFetchTime = frame.timestamp
        fetchWorldMapFeaturePoints(session: session)
    }
}

// MARK: - ARSessionDelegate

extension FeaturePointCloudService: ARSessionDelegate {

    func session(_ session: ARSession, didUpdate frame: ARFrame) {
        worldMappingStatus = frame.worldMappingStatus
        updateFrameFeaturePoints(from: frame)
        maybeFetchWorldMapFeaturePoints(for: frame, session: session)
    }
}
