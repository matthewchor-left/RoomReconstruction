//
//  PlayingAreaCaptureService.swift
//  RoomReconstruction
//

import ARKit
import Observation
import RealityKit
import UIKit
import simd

@Observable
final class PlayingAreaCaptureService: NSObject {

    private(set) var state: PlayingAreaCaptureState = .idle
    private(set) var statusText = "Detect a floor to outline a playing area."
    private(set) var vertices: [SIMD3<Float>] = []
    private(set) var floorPlaneID: String?

    private weak var arView: ARView?
    private var floorProjection: FloorPlaneProjection?
    private var cameraTrajectory: [SIMD3<Float>] = []
    private var preview: AnchorEntity?

    func bind(arView: ARView) {
        self.arView = arView
    }

    func unbind() {
        reset()
        arView = nil
    }

    func start(floor: FloorPlaneInfo) {
        guard let projection = FloorPlaneProjection(floor: floor) else {
            statusText = "The selected floor cannot be used for area capture."
            return
        }

        clearPreview()
        floorProjection = projection
        floorPlaneID = projection.id
        cameraTrajectory = []
        vertices = []
        state = .capturing
        statusText = "Walk the boundary, then tap Stop to close the area."
    }

    func stop() {
        guard state == .capturing else { return }
        guard PlayingAreaGeometry.isValidClosedPolygon(vertices) else {
            statusText = "Walk farther to record at least three distinct boundary points."
            return
        }

        state = .completed
        statusText = "Playing area closed with \(vertices.count) boundary points."
        refreshPreview()
    }

    func cancel() {
        reset(statusText: "Playing-area capture cancelled.")
    }

    func reset() {
        reset(statusText: "Detect a floor to outline a playing area.")
    }

    func reconcileFloor(_ floor: FloorPlaneInfo?) {
        guard state == .capturing || state == .completed else { return }
        guard let floor, let projection = FloorPlaneProjection(floor: floor) else { return }
        guard projection != floorProjection else { return }

        floorProjection = projection
        floorPlaneID = projection.id
        // A loaded completed area has vertices but no recorded camera trajectory to reproject.
        if !cameraTrajectory.isEmpty {
            vertices = projection.project(cameraTrajectory)
        }
        if state == .completed {
            statusText = cameraTrajectory.isEmpty
                ? "Playing area loaded; waiting to relocalize the floor."
                : "Playing area reprojected to the updated floor plane."
        }
        refreshPreview()
    }

    var snapshot: PlayingAreaSnapshot {
        PlayingAreaSnapshot(
            state: state,
            floorPlaneID: floorPlaneID,
            vertices: vertices.map { [$0.x, $0.y, $0.z] },
            center: PlayingAreaGeometry.center(of: vertices)
        )
    }

    func applyLoaded(_ snapshot: PlayingAreaSnapshot) {
        clearPreview()
        floorProjection = nil
        cameraTrajectory = []
        state = snapshot.state == .capturing ? .idle : snapshot.state
        floorPlaneID = snapshot.floorPlaneID
        vertices = snapshot.vertices.compactMap { values in
            guard values.count >= 3 else { return nil }
            return SIMD3(values[0], values[1], values[2])
        }

        switch state {
        case .idle:
            statusText = "Detect a floor to outline a playing area."
        case .capturing:
            statusText = "Playing-area capture was not restored."
        case .completed:
            statusText = "Playing area loaded with \(vertices.count) boundary points."
        }

        refreshPreview()
    }

    private func reset(statusText: String) {
        clearPreview()
        floorProjection = nil
        floorPlaneID = nil
        cameraTrajectory = []
        vertices = []
        state = .idle
        self.statusText = statusText
    }

    private func record(cameraPosition: SIMD3<Float>) {
        guard state == .capturing, let floorProjection else { return }
        guard PlayingAreaGeometry.shouldAppend(cameraPosition, to: cameraTrajectory) else { return }

        cameraTrajectory.append(cameraPosition)
        vertices = floorProjection.project(cameraTrajectory)
        statusText = "Recording \(vertices.count) boundary points. Tap Stop when finished."
        refreshPreview()
    }

    private func refreshPreview() {
        clearPreview()
        guard let arView, vertices.count >= 2 else { return }

        let root = AnchorEntity(world: .zero)
        root.addChild(
            ObjectBoundingBoxFactory.makePolyline(
                points: vertices,
                isClosed: state == .completed
            )
        )
        arView.scene.addAnchor(root)
        preview = root
    }

    private func clearPreview() {
        guard let preview else { return }
        arView?.scene.removeAnchor(preview)
        self.preview = nil
    }
}

extension PlayingAreaCaptureService: ARSessionDelegate {

    func session(_ session: ARSession, didUpdate frame: ARFrame) {
        guard case .normal = frame.camera.trackingState else { return }
        let cameraPosition = simd_make_float3(frame.camera.transform.columns.3)
        MainThread.perform {
            self.record(cameraPosition: cameraPosition)
        }
    }
}
