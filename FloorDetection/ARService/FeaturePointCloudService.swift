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

    var showFrameFeaturePoints = true {
        didSet { refreshVisibility() }
    }

    var showWorldMapFeaturePoints = true {
        didSet { refreshVisibility() }
    }

    private(set) var framePointCount = 0
    private(set) var worldMapPointCount = 0
    private(set) var worldMappingStatus: ARFrame.WorldMappingStatus = .notAvailable

    private weak var arView: ARView?

    private var framePointsAnchor: AnchorEntity?
    private var framePointsModel: ModelEntity?
    private var worldMapPointsAnchor: AnchorEntity?
    private var worldMapPointsModel: ModelEntity?

    private var lastWorldMapFetchTime: TimeInterval = 0
    private var lastFramePointPositions: [SIMD3<Float>] = []
    private var lastWorldMapPointPositions: [SIMD3<Float>] = []
    private var isFetchingWorldMap = false
    private let worldMapFetchInterval: TimeInterval = 2.0

    // MARK: - Lifecycle

    func bind(arView: ARView, session: ARSession) {
        self.arView = arView
        installSceneNodes(in: arView)
    }

    func unbind() {
        removeSceneNodes()
        framePointCount = 0
        worldMapPointCount = 0
        worldMappingStatus = .notAvailable
        lastWorldMapFetchTime = 0
        lastFramePointPositions = []
        lastWorldMapPointPositions = []
        isFetchingWorldMap = false
        arView = nil
    }

    func worldMapPointPositions(maxCount: Int = RoomBatchBuilder.worldMapPointCap) -> [SIMD3<Float>] {
        Array(lastWorldMapPointPositions.prefix(maxCount))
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

        refreshVisibility()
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

    func refreshVisibility() {
        MainThread.perform {
            self.framePointsModel?.isEnabled = self.showFrameFeaturePoints && !self.lastFramePointPositions.isEmpty
            self.worldMapPointsModel?.isEnabled = self.showWorldMapFeaturePoints && !self.lastWorldMapPointPositions.isEmpty
        }
    }

    private func updateFrameFeaturePoints(positions: [SIMD3<Float>]) {
        lastFramePointPositions = positions
        framePointsModel?.isEnabled = showFrameFeaturePoints

        guard showFrameFeaturePoints, let framePointsModel else {
            framePointCount = 0
            return
        }

        framePointCount = positions.count

        guard let mesh = PointCloudMeshFactory.mesh(from: positions) else {
            framePointsModel.isEnabled = false
            return
        }

        framePointsModel.model = ModelComponent(mesh: mesh, materials: framePointsModel.model?.materials ?? [])
        framePointsModel.isEnabled = !positions.isEmpty
    }

    private func fetchWorldMapFeaturePoints(session: ARSession) {
        guard !isFetchingWorldMap else { return }
        isFetchingWorldMap = true

        session.getCurrentWorldMap { [weak self] worldMap, error in
            guard let self else { return }

            let positions = worldMap?.rawFeaturePoints.points ?? []

            MainThread.perform {
                self.isFetchingWorldMap = false
                guard error == nil, worldMap != nil else { return }
                self.updateWorldMapFeaturePoints(positions: positions)
            }
        }
    }

    private func updateWorldMapFeaturePoints(positions: [SIMD3<Float>]) {
        lastWorldMapPointPositions = positions
        worldMapPointsModel?.isEnabled = showWorldMapFeaturePoints

        guard showWorldMapFeaturePoints, let worldMapPointsModel else {
            worldMapPointCount = 0
            return
        }

        worldMapPointCount = positions.count

        guard let mesh = PointCloudMeshFactory.mesh(from: positions) else {
            worldMapPointsModel.isEnabled = false
            return
        }

        worldMapPointsModel.model = ModelComponent(mesh: mesh, materials: worldMapPointsModel.model?.materials ?? [])
        worldMapPointsModel.isEnabled = !positions.isEmpty
    }

    private func maybeFetchWorldMapFeaturePoints(
        mappingStatus: ARFrame.WorldMappingStatus,
        timestamp: TimeInterval,
        session: ARSession
    ) {
        guard showWorldMapFeaturePoints else { return }
        guard mappingStatus == .extending || mappingStatus == .mapped else { return }

        let elapsed = timestamp - lastWorldMapFetchTime
        guard elapsed >= worldMapFetchInterval else { return }

        lastWorldMapFetchTime = timestamp
        fetchWorldMapFeaturePoints(session: session)
    }
}

// MARK: - ARSessionDelegate

extension FeaturePointCloudService: ARSessionDelegate {

    func session(_ session: ARSession, didUpdate frame: ARFrame) {
        let mappingStatus = frame.worldMappingStatus
        let timestamp = frame.timestamp
        let featurePointPositions = frame.rawFeaturePoints?.points ?? []

        MainThread.perform {
            self.worldMappingStatus = mappingStatus
            self.updateFrameFeaturePoints(positions: featurePointPositions)
            self.maybeFetchWorldMapFeaturePoints(
                mappingStatus: mappingStatus,
                timestamp: timestamp,
                session: session
            )
        }
    }
}
