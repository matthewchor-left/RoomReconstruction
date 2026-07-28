import ARKit
import AVFoundation
import XCTest
@testable import RoomReconstruction

@MainActor
final class RoomReconstructionTests: XCTestCase {

    func testPointQueueCoalescesRestoredAndNewAdds() {
        let queue = PointSyncQueue()
        let first = PointOp.add([FeaturePointSnapshot(id: 1, position: [1, 0, 0])])
        let second = PointOp.add([FeaturePointSnapshot(id: 2, position: [2, 0, 0])])
        let third = PointOp.add([FeaturePointSnapshot(id: 3, position: [3, 0, 0])])

        queue.enqueue(first)
        queue.enqueue(second)
        let failed = queue.drain()
        queue.enqueue(third)
        queue.restore(failed)

        XCTAssertEqual(
            queue.drain(),
            [.add([
                FeaturePointSnapshot(id: 1, position: [1, 0, 0]),
                FeaturePointSnapshot(id: 2, position: [2, 0, 0]),
                FeaturePointSnapshot(id: 3, position: [3, 0, 0])
            ])]
        )
    }

    func testResetDiscardsPendingOperations() {
        let queue = PointSyncQueue()
        queue.enqueue(.remove([1, 2]))

        queue.reset()

        XCTAssertEqual(queue.pendingCount, 0)
    }

    func testPointQueueSendsRemovalAfterInFlightAdd() {
        let queue = PointSyncQueue()
        let add = PointOp.add([FeaturePointSnapshot(id: 1, position: [1, 0, 0])])
        queue.enqueue(add)
        let inFlight = queue.drain()

        queue.enqueue(.remove([1]))
        queue.acknowledgeSent(inFlight)

        XCTAssertEqual(queue.drain(), [.remove([1])])
    }

    func testPointQueueCanForceRemovalForRestoredPoint() {
        let queue = PointSyncQueue()

        queue.enqueueRemoval([42], force: true)

        XCTAssertEqual(queue.drain(), [.remove([42])])
    }

    func testRoomEndpointRequiresExpectedPathAndHost() {
        XCTAssertNotNil(RoomServerURL.parseRoomEndpoint("http://10.1.3.59:9527/api/v1/room"))
        XCTAssertNil(RoomServerURL.parseRoomEndpoint("http://10.1.3.59:9527/api/health"))
        XCTAssertNil(RoomServerURL.parseRoomEndpoint("http:///api/v1/room"))
    }

    func testBetaCalibrationURLUsesRoomServerOrigin() throws {
        let roomURL = try XCTUnwrap(
            RoomServerURL.parseRoomEndpoint("http://10.1.3.59:9527/api/v1/room?ignored=true")
        )

        XCTAssertEqual(
            RoomServerURL.betaCalibrationURL(for: roomURL)?.absoluteString,
            "http://10.1.3.59:9527/api/v1/beta-calibration"
        )
    }

    func testRoomBatchUploadErrorIncludesStatusCode() {
        XCTAssertEqual(
            RoomBatchUploadError.badStatus(404).localizedDescription,
            "Server returned HTTP 404"
        )
    }

    func testSyncRetryBackoffCapsAtMaximumDelay() {
        XCTAssertEqual(RoomBatchSync.retryDelay(for: 1), 0.5)
        XCTAssertEqual(RoomBatchSync.retryDelay(for: 2), 1.0)
        XCTAssertEqual(RoomBatchSync.retryDelay(for: 20), RoomBatchSync.maximumRetryDelay)
    }

    func testCameraAuthorizationMessages() {
        XCTAssertNil(QRCodeScannerAuthorization.errorMessage(for: .authorized))
        XCTAssertEqual(
            QRCodeScannerAuthorization.errorMessage(for: .denied),
            "Camera access is required to scan the viewer QR code. Enable it in Settings."
        )
    }

    func testWorldMappingStatusLabels() {
        XCTAssertEqual(WorldMappingStatusLabel.protocolValue(.notAvailable), "not_available")
        XCTAssertEqual(WorldMappingStatusLabel.displayValue(.notAvailable), "not available")
        XCTAssertEqual(WorldMappingStatusLabel.displayValue(.mapped), "mapped")
    }

    func testPlaneQueueCoalescesLatestUpsert() {
        let queue = PlaneSyncQueue()
        queue.enqueueUpsert(plane(id: "plane", width: 1))
        queue.enqueueUpsert(plane(id: "plane", width: 2))

        let ops = queue.drain()

        XCTAssertEqual(ops, [.upsert([plane(id: "plane", width: 2)])])
    }

    func testPlaneQueueCancelsUnsentUpsertOnRemoval() {
        let queue = PlaneSyncQueue()
        queue.enqueueUpsert(plane(id: "plane"))
        queue.enqueueRemove(["plane"])

        XCTAssertTrue(queue.drain().isEmpty)
    }

    func testPlaneQueueRestoresFailedUpsertAndAcknowledgesRemoval() {
        let queue = PlaneSyncQueue()
        let snapshot = plane(id: "plane")
        queue.enqueueUpsert(snapshot)
        let failed = queue.drain()

        queue.restore(failed)
        let retried = queue.drain()
        queue.acknowledgeSent(retried)
        queue.enqueueRemove(["plane"])

        XCTAssertEqual(queue.drain(), [.remove(["plane"])])
    }

    func testPlaneQueueResetDiscardsPendingOperations() {
        let queue = PlaneSyncQueue()
        queue.enqueueUpsert(plane(id: "plane"))

        queue.reset()

        XCTAssertTrue(queue.drain().isEmpty)
    }

    func testFloorProjectionProjectsCameraPositionOntoFloor() throws {
        let floor = FloorPlaneInfo(
            id: UUID(),
            transform: matrix(origin: [0, 2, 0]),
            width: 4,
            depth: 4,
            height: 2,
            classificationLabel: "Floor"
        )

        let projected = try XCTUnwrap(FloorPlaneProjection(floor: floor)).project([1, 10, 3])

        XCTAssertEqual(projected, [1, 2, 3])
    }

    func testFloorProjectionSupportsTiltedFloorPlane() throws {
        let transform = simd_float4x4(columns: (
            SIMD4(0, 1, 0, 0),
            SIMD4(-1, 0, 0, 0),
            SIMD4(0, 0, 1, 0),
            SIMD4(0, 0, 0, 1)
        ))
        let floor = FloorPlaneInfo(
            id: UUID(),
            transform: transform,
            width: 4,
            depth: 4,
            height: 0,
            classificationLabel: "Floor"
        )

        let projected = try XCTUnwrap(FloorPlaneProjection(floor: floor)).project([5, 2, 3])

        XCTAssertEqual(projected, [0, 2, 3])
    }

    func testFloorProjectionReappliesFloorHitsAfterFloorRefinement() throws {
        let initial = try XCTUnwrap(FloorPlaneProjection(floor: FloorPlaneInfo(
            id: UUID(),
            transform: matrix(origin: [0, 0, 0]),
            width: 4,
            depth: 4,
            height: 0,
            classificationLabel: "Floor"
        )))
        let refined = try XCTUnwrap(FloorPlaneProjection(floor: FloorPlaneInfo(
            id: UUID(),
            transform: matrix(origin: [0, 1, 0]),
            width: 4,
            depth: 4,
            height: 1,
            classificationLabel: "Floor"
        )))
        let floorHits: [SIMD3<Float>] = [[0, 0, 0], [1, 0, 1], [2, 0, 2]]

        XCTAssertEqual(initial.project(floorHits), [[0, 0, 0], [1, 0, 1], [2, 0, 2]])
        XCTAssertEqual(refined.project(floorHits), [[0, 1, 0], [1, 1, 1], [2, 1, 2]])
    }

    func testAimRayHitsConfirmedFloorWithinDistanceCap() throws {
        let floor = try XCTUnwrap(FloorPlaneProjection(floor: FloorPlaneInfo(
            id: UUID(),
            transform: matrix(origin: [0, 0, 0]),
            width: 4,
            depth: 4,
            height: 0,
            classificationLabel: "Floor"
        )))

        let hit = try XCTUnwrap(floor.aimHit(
            cameraPosition: [1, 3, 1],
            rayDirection: [0, -1, 0]
        ))

        XCTAssertEqual(hit, [1, 0, 1])
    }

    func testAimRayRejectsHitBeyondDistanceCap() throws {
        let floor = try XCTUnwrap(FloorPlaneProjection(floor: FloorPlaneInfo(
            id: UUID(),
            transform: matrix(origin: [0, 0, 0]),
            width: 4,
            depth: 4,
            height: 0,
            classificationLabel: "Floor"
        )))

        XCTAssertNil(floor.aimHit(
            cameraPosition: [0, 10, 0],
            rayDirection: [0, -1, 0]
        ))
    }

    func testAimRayRejectsParallelRayAndBehindCameraHit() throws {
        let floor = try XCTUnwrap(FloorPlaneProjection(floor: FloorPlaneInfo(
            id: UUID(),
            transform: matrix(origin: [0, 0, 0]),
            width: 4,
            depth: 4,
            height: 0,
            classificationLabel: "Floor"
        )))

        XCTAssertNil(floor.aimHit(
            cameraPosition: [0, 1, 0],
            rayDirection: [1, 0, 0]
        ))
        XCTAssertNil(floor.aimHit(
            cameraPosition: [0, 1, 0],
            rayDirection: [0, 1, 0]
        ))
    }

    func testPlayingAreaGeometryFiltersNearbySamplesAndRequiresThreeVertices() {
        let start = SIMD3<Float>(0, 0, 0)
        XCTAssertFalse(PlayingAreaGeometry.shouldAppend([0.05, 0, 0], to: [start]))
        XCTAssertTrue(PlayingAreaGeometry.shouldAppend([0.1, 0, 0], to: [start]))
        XCTAssertFalse(PlayingAreaGeometry.isValidClosedPolygon([start, [1, 0, 0]]))
        XCTAssertTrue(PlayingAreaGeometry.isValidClosedPolygon([start, [1, 0, 0], [0, 0, 1]]))
    }

    func testPlayingAreaGeometryCenterAveragesVertices() {
        let center = PlayingAreaGeometry.center(of: [
            SIMD3(0, 0, 0),
            SIMD3(1, 0, 0),
            SIMD3(0, 0, 1),
        ])

        XCTAssertNotNil(center)
        XCTAssertEqual(center?.count, 3)
        XCTAssertEqual(Double(center![0]), 1.0 / 3.0, accuracy: 0.001)
        XCTAssertEqual(Double(center![1]), 0, accuracy: 0.001)
        XCTAssertEqual(Double(center![2]), 1.0 / 3.0, accuracy: 0.001)
    }

    func testRoomBatchPostResponseDefaultsMissingRegisterSceneFlag() throws {
        let data = Data("{\"ok\":true}".utf8)
        let response = try JSONDecoder().decode(RoomBatchPostResponse.self, from: data)

        XCTAssertTrue(response.ok)
        XCTAssertFalse(response.isRegisterScenePresented)
    }

    func testRoomBatchPostResponseDecodesRegisterSceneFlag() throws {
        let data = Data("{\"ok\":true,\"isRegisterScenePresented\":true}".utf8)
        let response = try JSONDecoder().decode(RoomBatchPostResponse.self, from: data)

        XCTAssertTrue(response.ok)
        XCTAssertTrue(response.isRegisterScenePresented)
    }

    func testRoomMapStoreSaveCreatesFiles() throws {
        let baseURL = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        let store = RoomMapStore(baseURL: baseURL)

        let state = SavedRoomMapState(
            formatVersion: SavedRoomMapState.currentFormatVersion,
            savedAt: 1_000,
            worldMappingStatus: "mapped",
            trackingState: "normal",
            planes: [],
            worldPoints: [FeaturePointSnapshot(id: 7, position: [1, 2, 3])],
            playingArea: PlayingAreaSnapshot(
                state: .idle,
                floorPlaneID: nil,
                vertices: [],
                center: nil
            ),
            playground: PlaygroundSnapshot(
                detected: false,
                tracked: nil,
                name: nil,
                position: nil,
                transform: nil,
                center: nil,
                extent: nil,
                error: nil
            ),
            screen: ScreenSnapshot(
                detected: false,
                tracked: nil,
                held: nil,
                transform: nil,
                width: nil,
                height: nil,
                error: nil
            )
        )

        let manifest = try store.save(
            displayName: "Test Map",
            snapshot: RoomMapSnapshot(worldMapData: Data([0x01, 0x02]), state: state)
        )

        let mapURL = baseURL.appendingPathComponent(manifest.id, isDirectory: true)
        XCTAssertTrue(FileManager.default.fileExists(atPath: mapURL.path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: mapURL.appendingPathComponent("manifest.json").path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: mapURL.appendingPathComponent("state.json").path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: mapURL.appendingPathComponent("worldmap.data").path))

        let maps = try store.listMaps()
        XCTAssertEqual(maps.count, 1)
        XCTAssertEqual(maps[0].displayName, "Test Map")

        let decodedState = try JSONDecoder().decode(
            SavedRoomMapState.self,
            from: Data(contentsOf: mapURL.appendingPathComponent("state.json"))
        )
        XCTAssertEqual(decodedState, state)
    }

    func testRoomMapNameFormatterRejectsBlankNames() {
        XCTAssertNil(RoomMapNameFormatter.sanitized("   "))
        XCTAssertEqual(RoomMapNameFormatter.sanitized("  Lab  "), "Lab")
    }

    func testRoomMapStoreLoadRoundTrip() throws {
        let baseURL = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        let store = RoomMapStore(baseURL: baseURL)
        let state = makeSavedRoomMapState()

        let manifest = try store.save(
            displayName: "Round Trip",
            snapshot: RoomMapSnapshot(worldMapData: Data([0x01, 0x02]), state: state)
        )

        let loaded = try store.load(id: manifest.id)
        XCTAssertEqual(loaded.manifest, manifest)
        XCTAssertEqual(loaded.snapshot.state, state)
        XCTAssertEqual(loaded.snapshot.worldMapData, Data([0x01, 0x02]))
    }

    func testRoomMapBootstrapBuilderCreatesFullSnapshotBatch() {
        let sessionId = UUID()
        let state = makeSavedRoomMapState(
            planes: [plane(id: "floor-a")],
            worldPoints: [FeaturePointSnapshot(id: 9, position: [1, 2, 3])]
        )

        let batch = RoomMapBootstrapBuilder.make(sessionId: sessionId, state: state)

        XCTAssertEqual(batch.sessionId, sessionId.uuidString)
        XCTAssertEqual(batch.sequence, 1)
        XCTAssertEqual(batch.pointOps.count, 1)
        XCTAssertEqual(batch.pointOps[0].points?.count, 1)
        XCTAssertEqual(batch.planeOps.count, 1)
        XCTAssertEqual(batch.planeOps[0].planes?.count, 1)
        XCTAssertEqual(batch.playingArea.state, .idle)
        XCTAssertTrue(batch.objects.playground.detected)
        XCTAssertTrue(batch.objects.screen.detected)
    }

    func testDetectionSnapshotBuilderMatrixRoundTrip() {
        let original = matrix(origin: SIMD3(1, 2, 3))
        let array = DetectionSnapshotBuilder.matrixArray(original)
        let restored = DetectionSnapshotBuilder.matrix(from: array)

        XCTAssertEqual(restored, original)
    }

    private func makeSavedRoomMapState(
        planes: [PlaneSnapshot] = [],
        worldPoints: [FeaturePointSnapshot] = [FeaturePointSnapshot(id: 7, position: [1, 2, 3])]
    ) -> SavedRoomMapState {
        SavedRoomMapState(
            formatVersion: SavedRoomMapState.currentFormatVersion,
            savedAt: 1_000,
            worldMappingStatus: "mapped",
            trackingState: "normal",
            planes: planes,
            worldPoints: worldPoints,
            playingArea: PlayingAreaSnapshot(
                state: .idle,
                floorPlaneID: nil,
                vertices: [],
                center: nil
            ),
            playground: PlaygroundSnapshot(
                detected: true,
                tracked: true,
                name: "Playground",
                position: [0, 0, 0],
                transform: [1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1],
                center: [0, 0, 0],
                extent: [1, 1, 1],
                error: nil
            ),
            screen: ScreenSnapshot(
                detected: true,
                tracked: true,
                held: nil,
                transform: [1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1],
                width: 1.6,
                height: 0.9,
                error: nil
            )
        )
    }

    func testDisplayScaleEstimatorUsesFullHeightTagLayout() {
        let estimate = DisplayScaleEstimator.estimate(seedPhysicalWidth: 0.30, estimatedScaleFactor: 1.12)

        XCTAssertEqual(Double(estimate.measuredTagSizeM), 0.336, accuracy: 0.001)
        XCTAssertEqual(Double(estimate.displayHeightM), 0.336, accuracy: 0.001)
        XCTAssertEqual(Double(estimate.displayWidthM), 0.336 * (1920.0 / 1080.0), accuracy: 0.001)
        XCTAssertEqual(Double(estimate.displayDiagonalM), Double(estimate.displayHeightM) * sqrt(337) / 9, accuracy: 0.001)
    }

    func testRoomSceneMountsARViewOnlyInSetupAndLive() {
        XCTAssertFalse(RoomScene.connect.mountsARView)
        XCTAssertFalse(RoomScene.home.mountsARView)
        XCTAssertTrue(RoomScene.setup.mountsARView)
        XCTAssertTrue(RoomScene.live.mountsARView)
    }

    func testBetaCalibrationAvailableOnlyInLiveScene() {
        XCTAssertFalse(RoomScene.connect.allowsBetaCalibration)
        XCTAssertFalse(RoomScene.home.allowsBetaCalibration)
        XCTAssertFalse(RoomScene.setup.allowsBetaCalibration)
        XCTAssertTrue(RoomScene.live.allowsBetaCalibration)
    }

    func testRoomFlowCoordinatorStartsOnConnectScene() {
        let coordinator = RoomFlowCoordinator()

        XCTAssertEqual(coordinator.scene, .connect)
        XCTAssertNil(coordinator.setupStage)
    }

    func testRoomFlowCoordinatorStartLoadedSetupRunStoresPendingMapID() {
        let coordinator = RoomFlowCoordinator()
        coordinator.connectSucceeded()

        coordinator.startLoadedSetupRun(mapID: "lab-map")

        XCTAssertEqual(coordinator.pendingLoadMapID, "lab-map")
        XCTAssertEqual(coordinator.setupRunKind, .load)
        XCTAssertEqual(coordinator.setupStage, .relocalizing)
    }

    func testRoomFlowCoordinatorDisconnectClearsPendingLoadMapID() {
        let coordinator = RoomFlowCoordinator()
        coordinator.connectSucceeded()
        coordinator.startLoadedSetupRun(mapID: "lab-map")

        coordinator.disconnect()

        XCTAssertNil(coordinator.pendingLoadMapID)
        XCTAssertEqual(coordinator.scene, .connect)
    }

    func testRoomFlowCoordinatorConnectSucceededMovesToHome() {
        let coordinator = RoomFlowCoordinator()

        coordinator.connectSucceeded()

        XCTAssertEqual(coordinator.scene, .home)
    }

    func testRoomFlowCoordinatorDisconnectResetsToConnect() {
        let coordinator = RoomFlowCoordinator()
        coordinator.connectSucceeded()
        coordinator.startCreateSetupRun()
        coordinator.advanceSetupStage()

        coordinator.disconnect()

        XCTAssertEqual(coordinator.scene, .connect)
        XCTAssertNil(coordinator.setupStage)
        XCTAssertNil(coordinator.setupRunKind)
        XCTAssertTrue(coordinator.invalidatedConfirmationStages.isEmpty)
    }

    func testRoomFlowCoordinatorCreatePathAdvancesThroughSetupStages() {
        let coordinator = RoomFlowCoordinator()
        coordinator.connectSucceeded()
        coordinator.startCreateSetupRun()

        XCTAssertEqual(coordinator.setupStage, .scanning)
        XCTAssertEqual(coordinator.setupRunKind, .create)

        coordinator.advanceSetupStage()
        XCTAssertEqual(coordinator.setupStage, .floorSelect)

        coordinator.advanceSetupStage()
        XCTAssertEqual(coordinator.setupStage, .screenSelect)

        coordinator.advanceSetupStage()
        XCTAssertEqual(coordinator.setupStage, .playingArea)
    }

    func testRoomFlowCoordinatorLoadedPathStartsAtRelocalizing() {
        let coordinator = RoomFlowCoordinator()
        coordinator.connectSucceeded()
        coordinator.startLoadedSetupRun(mapID: "test-map")

        XCTAssertEqual(coordinator.setupRunKind, .load)
        XCTAssertEqual(coordinator.setupStage, .relocalizing)

        coordinator.advanceSetupStage()
        XCTAssertEqual(coordinator.setupStage, .floorSelect)
    }

    func testRoomFlowCoordinatorEnterLiveRequiresPlayingArea() {
        let coordinator = RoomFlowCoordinator()
        coordinator.connectSucceeded()
        coordinator.startCreateSetupRun()
        coordinator.advanceSetupStage()

        coordinator.enterLive()

        XCTAssertEqual(coordinator.scene, .setup)
        XCTAssertEqual(coordinator.setupStage, .floorSelect)

        coordinator.advanceSetupStage()
        coordinator.advanceSetupStage()
        coordinator.enterLive()

        XCTAssertEqual(coordinator.scene, .live)
        XCTAssertNil(coordinator.setupStage)
        XCTAssertNil(coordinator.setupRunKind)
    }

    func testRoomFlowCoordinatorAbortSetupRunReturnsToHome() {
        let coordinator = RoomFlowCoordinator()
        coordinator.connectSucceeded()
        coordinator.startCreateSetupRun()

        coordinator.abortSetupRunToHome()

        XCTAssertEqual(coordinator.scene, .home)
        XCTAssertNil(coordinator.setupStage)
        XCTAssertNil(coordinator.pendingLoadMapID)
    }

    func testRoomFlowCoordinatorGoBackInvalidatesLaterConfirmations() {
        let coordinator = RoomFlowCoordinator()
        coordinator.connectSucceeded()
        coordinator.startCreateSetupRun()
        coordinator.advanceSetupStage()
        coordinator.advanceSetupStage()
        coordinator.advanceSetupStage()

        XCTAssertEqual(coordinator.setupStage, .playingArea)

        coordinator.goBackInSetup()

        XCTAssertEqual(coordinator.setupStage, .screenSelect)
        XCTAssertEqual(coordinator.invalidatedConfirmationStages, [.playingArea])

        coordinator.goBackInSetup()

        XCTAssertEqual(coordinator.setupStage, .floorSelect)
        XCTAssertEqual(
            coordinator.invalidatedConfirmationStages,
            [.screenSelect, .playingArea]
        )
    }

    func testRoomFlowCoordinatorGoBackFromFloorSelectReturnsToScanningForCreate() {
        let coordinator = RoomFlowCoordinator()
        coordinator.connectSucceeded()
        coordinator.startCreateSetupRun()
        coordinator.advanceSetupStage()

        coordinator.goBackInSetup()

        XCTAssertEqual(coordinator.setupStage, .scanning)
        XCTAssertEqual(
            coordinator.invalidatedConfirmationStages,
            [.floorSelect, .screenSelect, .playingArea]
        )
    }

    func testRoomFlowCoordinatorGoBackFromFloorSelectReturnsToRelocalizingForLoad() {
        let coordinator = RoomFlowCoordinator()
        coordinator.connectSucceeded()
        coordinator.startLoadedSetupRun(mapID: "test-map")
        coordinator.advanceSetupStage()

        coordinator.goBackInSetup()

        XCTAssertEqual(coordinator.setupStage, .relocalizing)
        XCTAssertEqual(
            coordinator.invalidatedConfirmationStages,
            [.floorSelect, .screenSelect, .playingArea]
        )
    }

    func testRoomFlowCoordinatorCanGoBackInSetup() {
        let coordinator = RoomFlowCoordinator()
        coordinator.connectSucceeded()
        coordinator.startCreateSetupRun()

        XCTAssertFalse(coordinator.canGoBackInSetup())

        coordinator.advanceSetupStage()

        XCTAssertTrue(coordinator.canGoBackInSetup())
    }

    func testScanReadinessRequiresNormalTrackingAndMappedWorld() {
        XCTAssertTrue(
            ScanReadiness.isScanComplete(
                trackingState: .normal,
                worldMappingStatus: .mapped
            )
        )
        XCTAssertFalse(
            ScanReadiness.isScanComplete(
                trackingState: .limited(.initializing),
                worldMappingStatus: .mapped
            )
        )
        XCTAssertFalse(
            ScanReadiness.isScanComplete(
                trackingState: .normal,
                worldMappingStatus: .extending
            )
        )
    }

    func testScanReadinessTrackingNormal() {
        XCTAssertTrue(ScanReadiness.isTrackingNormal(.normal))
        XCTAssertFalse(ScanReadiness.isTrackingNormal(.limited(.relocalizing)))
        XCTAssertFalse(ScanReadiness.isTrackingNormal(nil))
    }

    func testSetupStagePolicyLiveEnablesFullSync() {
        let configuration = SetupStagePolicy.configuration(
            scene: .live,
            setupStage: nil,
            hasPendingLoadedMapState: false
        )

        XCTAssertTrue(configuration.allowsPlaneSyncEnqueue)
        XCTAssertTrue(configuration.allowsPointSyncEnqueue)
        XCTAssertTrue(configuration.liveMapSyncEnabled)
        XCTAssertFalse(configuration.aprilTagDetectionEnabled)
    }

    func testRoomFlowCoordinatorDisconnectFromLiveReturnsToConnect() {
        let coordinator = RoomFlowCoordinator()
        coordinator.connectSucceeded()
        coordinator.startCreateSetupRun()
        coordinator.advanceSetupStage()
        coordinator.advanceSetupStage()
        coordinator.advanceSetupStage()
        coordinator.enterLive()

        XCTAssertEqual(coordinator.scene, .live)

        coordinator.disconnect()

        XCTAssertEqual(coordinator.scene, .connect)
        XCTAssertNil(coordinator.setupStage)
        XCTAssertNil(coordinator.setupRunKind)
    }

    func testSetupStagePolicyScanningEnablesPlaneAndPointSync() {
        let configuration = SetupStagePolicy.configuration(
            scene: .setup,
            setupStage: .scanning,
            hasPendingLoadedMapState: false
        )

        XCTAssertTrue(configuration.allowsPlaneSyncEnqueue)
        XCTAssertTrue(configuration.allowsPointSyncEnqueue)
        XCTAssertTrue(configuration.liveMapSyncEnabled)
    }

    func testSetupStagePolicyRelocalizingDisablesLiveSync() {
        let configuration = SetupStagePolicy.configuration(
            scene: .setup,
            setupStage: .relocalizing,
            hasPendingLoadedMapState: true
        )

        XCTAssertFalse(configuration.allowsPlaneSyncEnqueue)
        XCTAssertFalse(configuration.allowsPointSyncEnqueue)
        XCTAssertFalse(configuration.liveMapSyncEnabled)
    }

    func testSetupStagePolicyLoadedConfirmStagesKeepDeferredGeometry() {
        let configuration = SetupStagePolicy.configuration(
            scene: .setup,
            setupStage: .floorSelect,
            hasPendingLoadedMapState: true
        )

        XCTAssertFalse(configuration.allowsPlaneSyncEnqueue)
        XCTAssertFalse(configuration.allowsPointSyncEnqueue)
        XCTAssertFalse(configuration.liveMapSyncEnabled)
    }

    func testSetupStagePolicyFloorSelectDisablesLivePlaneSync() {
        let configuration = SetupStagePolicy.configuration(
            scene: .setup,
            setupStage: .floorSelect,
            hasPendingLoadedMapState: false
        )

        XCTAssertFalse(configuration.allowsPlaneSyncEnqueue)
        XCTAssertTrue(configuration.allowsPointSyncEnqueue)
        XCTAssertTrue(configuration.liveMapSyncEnabled)
        XCTAssertTrue(configuration.floorSelectionFocusEnabled)
        XCTAssertFalse(configuration.screenSelectionFocusEnabled)
    }

    func testSetupStagePolicyScreenSelectEnablesScreenSelectionFocus() {
        let configuration = SetupStagePolicy.configuration(
            scene: .setup,
            setupStage: .screenSelect,
            hasPendingLoadedMapState: false
        )

        XCTAssertFalse(configuration.floorSelectionFocusEnabled)
        XCTAssertTrue(configuration.screenSelectionFocusEnabled)
    }

    func testPlaneSelectionAppearanceUsesEdgePrimaryFillOnFloorSelect() {
        let candidate = PlaneVisualizationStyle.appearance(
            alignment: .horizontal,
            mode: .floorSelect,
            floorHighlight: .candidate,
            screenHighlight: .none
        )
        let inactive = PlaneVisualizationStyle.appearance(
            alignment: .horizontal,
            mode: .floorSelect,
            floorHighlight: .none,
            screenHighlight: .none
        )
        let hiddenVertical = PlaneVisualizationStyle.appearance(
            alignment: .vertical,
            mode: .floorSelect,
            floorHighlight: .none,
            screenHighlight: .none
        )

        XCTAssertEqual(
            candidate.fillColor.cgColor.alpha,
            PlaneVisualizationStyle.activeFillAlpha,
            accuracy: 0.001
        )
        XCTAssertEqual(candidate.edge?.style, .solid)
        XCTAssertEqual(
            inactive.fillColor.cgColor.alpha,
            PlaneVisualizationStyle.dimmedFillAlpha,
            accuracy: 0.001
        )
        XCTAssertEqual(inactive.edge?.style, .dashed)
        XCTAssertFalse(hiddenVertical.showsFill)
        XCTAssertNil(hiddenVertical.edge)
    }

    func testPlaneSelectionAppearanceUsesTealEdgeOnScreenSelect() {
        let candidate = PlaneVisualizationStyle.appearance(
            alignment: .vertical,
            mode: .screenSelect,
            floorHighlight: .none,
            screenHighlight: .candidate
        )
        let inactive = PlaneVisualizationStyle.appearance(
            alignment: .vertical,
            mode: .screenSelect,
            floorHighlight: .none,
            screenHighlight: .none
        )
        let hiddenHorizontal = PlaneVisualizationStyle.appearance(
            alignment: .horizontal,
            mode: .screenSelect,
            floorHighlight: .none,
            screenHighlight: .none
        )

        XCTAssertEqual(candidate.edge?.style, .solid)
        XCTAssertEqual(inactive.edge?.style, .dashed)
        XCTAssertEqual(
            candidate.fillColor.cgColor.alpha,
            PlaneVisualizationStyle.activeFillAlpha,
            accuracy: 0.001
        )
        XCTAssertFalse(hiddenHorizontal.showsFill)
        XCTAssertNil(hiddenHorizontal.edge)
    }

    func testDiscoveryAppearanceUsesAlignmentColorsAndDashedEdges() {
        let horizontal = PlaneVisualizationStyle.appearance(
            alignment: .horizontal,
            mode: .discovery,
            floorHighlight: .confirmed,
            screenHighlight: .none
        )
        let vertical = PlaneVisualizationStyle.appearance(
            alignment: .vertical,
            mode: .discovery,
            floorHighlight: .none,
            screenHighlight: .confirmed
        )

        XCTAssertEqual(horizontal.edge?.style, .dashed)
        XCTAssertEqual(vertical.edge?.style, .dashed)
        XCTAssertEqual(
            horizontal.fillColor.cgColor.alpha,
            PlaneVisualizationStyle.activeFillAlpha,
            accuracy: 0.001
        )
        XCTAssertEqual(
            vertical.fillColor.cgColor.alpha,
            PlaneVisualizationStyle.activeFillAlpha,
            accuracy: 0.001
        )
    }

    func testDashedPolylineCreatesMultipleSegments() {
        let polyline = ObjectBoundingBoxFactory.makeDashedPolyline(
            points: [
                SIMD3(0, 0, 0),
                SIMD3(1, 0, 0),
                SIMD3(1, 0, 1),
                SIMD3(0, 0, 1),
            ],
            isClosed: true,
            dashLength: 0.1,
            gapLength: 0.1,
            thickness: 0.01,
            color: .green
        )

        XCTAssertGreaterThan(polyline.children.count, 4)
    }

    func testFloorSelectionModelSuggestedDoesNotConfirm() {
        let suggested = UUID()
        var model = FloorSelectionModel()
        model.updateSuggested(suggested)

        XCTAssertEqual(model.candidateFloorID, suggested)
        XCTAssertFalse(model.hasConfirmedFloor)
        XCTAssertEqual(model.highlightRole(for: suggested), .candidate)
        XCTAssertFalse(model.isSelectedFloorForSync(planeID: suggested))
    }

    func testFloorSelectionModelConfirmRequiresCandidate() {
        var model = FloorSelectionModel()
        XCTAssertNil(model.confirmFloor())
        XCTAssertFalse(model.hasConfirmedFloor)
    }

    func testFloorSelectionModelConfirmSetsConfirmedFloor() {
        let suggested = UUID()
        let alternate = UUID()
        var model = FloorSelectionModel()
        model.updateSuggested(suggested)
        model.selectCandidate(alternate)

        XCTAssertEqual(model.confirmFloor(), alternate)
        XCTAssertTrue(model.hasConfirmedFloor)
        XCTAssertEqual(model.highlightRole(for: alternate), .confirmed)
        XCTAssertTrue(model.isSelectedFloorForSync(planeID: alternate))
        XCTAssertFalse(model.isSelectedFloorForSync(planeID: suggested))
    }

    func testFloorSelectionModelClearConfirmationResetsSyncFlag() {
        let floorID = UUID()
        var model = FloorSelectionModel()
        model.updateSuggested(floorID)
        XCTAssertEqual(model.confirmFloor(), floorID)

        model.clearConfirmation()

        XCTAssertFalse(model.hasConfirmedFloor)
        XCTAssertFalse(model.isSelectedFloorForSync(planeID: floorID))
    }

    func testScreenSnapshotFromPlaneUsesTransformAndExtent() {
        let transform = matrix(origin: SIMD3(1, 1.5, 2))
        let screen = ScreenPlaneInfo(
            id: UUID(),
            transform: transform,
            width: 2.4,
            height: 1.35,
            classificationLabel: "Wall"
        )

        let snapshot = DetectionSnapshotBuilder.screenSnapshot(from: screen)

        XCTAssertTrue(snapshot.detected)
        XCTAssertEqual(snapshot.tracked, true)
        XCTAssertNil(snapshot.held)
        XCTAssertEqual(snapshot.transform, DetectionSnapshotBuilder.matrixArray(transform))
        XCTAssertEqual(snapshot.width, 2.4)
        XCTAssertEqual(snapshot.height, 1.35)
        XCTAssertNil(snapshot.error)
    }

    func testScreenSelectionModelConfirmRequiresCandidate() {
        var model = ScreenSelectionModel()
        XCTAssertNil(model.confirmScreen())
        XCTAssertFalse(model.hasConfirmedScreen)
    }

    func testScreenSelectionModelConfirmSetsConfirmedScreen() {
        let screenID = UUID()
        var model = ScreenSelectionModel()
        model.selectCandidate(screenID)

        XCTAssertEqual(model.confirmScreen(), screenID)
        XCTAssertTrue(model.hasConfirmedScreen)
        XCTAssertEqual(model.highlightRole(for: screenID), .confirmed)
    }

    func testScreenSelectionModelClearConfirmationResetsState() {
        let screenID = UUID()
        var model = ScreenSelectionModel()
        model.selectCandidate(screenID)
        XCTAssertEqual(model.confirmScreen(), screenID)

        model.clearConfirmation()

        XCTAssertFalse(model.hasConfirmedScreen)
        XCTAssertTrue(model.hasScreenCandidate)
        XCTAssertEqual(model.highlightRole(for: screenID), .candidate)
    }

    func testARServiceContainerApplyStagePolicyGatesSyncEnqueue() {
        let container = ARServiceContainer()

        container.applyStagePolicy(scene: .setup, setupStage: .relocalizing)

        XCTAssertFalse(container.planeDetection.allowsLiveSyncEnqueue)
        XCTAssertFalse(container.featurePointCloud.allowsLiveSyncEnqueue)
        XCTAssertFalse(container.liveMapSyncEnabled)

        container.applyStagePolicy(scene: .setup, setupStage: .scanning)

        XCTAssertTrue(container.planeDetection.allowsLiveSyncEnqueue)
        XCTAssertTrue(container.featurePointCloud.allowsLiveSyncEnqueue)
        XCTAssertTrue(container.liveMapSyncEnabled)
    }

    func testARServiceContainerApplyStagePolicyLiveEnablesFullSync() {
        let container = ARServiceContainer()

        container.applyStagePolicy(scene: .live, setupStage: nil)

        XCTAssertTrue(container.planeDetection.allowsLiveSyncEnqueue)
        XCTAssertTrue(container.featurePointCloud.allowsLiveSyncEnqueue)
        XCTAssertTrue(container.liveMapSyncEnabled)
    }

    func testPlayingAreaCaptureStartsAndCancelsWithoutARView() {
        let service = PlayingAreaCaptureService()
        let floor = FloorPlaneInfo(
            id: UUID(),
            transform: matrix(origin: .zero),
            width: 4,
            depth: 4,
            height: 0,
            classificationLabel: "Floor"
        )

        service.start(floor: floor)

        XCTAssertEqual(service.snapshot.state, .capturing)
        XCTAssertEqual(service.snapshot.floorPlaneID, floor.id.uuidString)
        XCTAssertTrue(service.snapshot.vertices.isEmpty)

        service.cancel()

        XCTAssertEqual(service.snapshot.state, .idle)
        XCTAssertNil(service.snapshot.floorPlaneID)
    }

    func testApplyInvalidatedConfirmationStagesResetsPlayingArea() {
        let container = ARServiceContainer()
        container.playingAreaCapture.applyLoaded(completedPlayingAreaSnapshot())

        container.applyInvalidatedConfirmationStages([.playingArea])

        XCTAssertEqual(container.playingAreaCapture.state, .idle)
        XCTAssertTrue(container.playingAreaCapture.vertices.isEmpty)
    }

    func testConfirmPlayingAreaAndSyncRequiresCompletedState() {
        let container = ARServiceContainer()

        XCTAssertFalse(container.confirmPlayingAreaAndSync())

        container.playingAreaCapture.applyLoaded(completedPlayingAreaSnapshot())

        XCTAssertTrue(container.confirmPlayingAreaAndSync())
    }

    private func completedPlayingAreaSnapshot() -> PlayingAreaSnapshot {
        PlayingAreaSnapshot(
            state: .completed,
            floorPlaneID: UUID().uuidString,
            vertices: [
                [0, 0, 0],
                [1, 0, 0],
                [0, 0, 1],
            ],
            center: [1 / 3, 0, 1 / 3]
        )
    }

    private func plane(id: String, width: Float = 1) -> PlaneSnapshot {
        PlaneSnapshot(
            id: id,
            alignment: "horizontal",
            classification: "Floor",
            position: [0, 0, 0],
            center: [0, 0, 0],
            rotationOnYAxis: 0,
            transform: [1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1],
            extent: PlaneExtentSnapshot(width: width, depth: 1),
            geometry: nil,
            isSelectedFloor: true
        )
    }

    private func matrix(origin: SIMD3<Float>) -> simd_float4x4 {
        simd_float4x4(
            columns: (
                SIMD4(1, 0, 0, 0),
                SIMD4(0, 1, 0, 0),
                SIMD4(0, 0, 1, 0),
                SIMD4(origin.x, origin.y, origin.z, 1)
            )
        )
    }
}
