import ARKit
import AVFoundation
import XCTest
@testable import RoomReconstruction

final class RoomReconstructionTests: XCTestCase {

    func testRestoredOperationsPrecedeNewOperations() {
        let queue = PointSyncQueue()
        let first = PointOp.add([FeaturePointSnapshot(id: 1, position: [1, 0, 0])])
        let second = PointOp.add([FeaturePointSnapshot(id: 2, position: [2, 0, 0])])
        let third = PointOp.add([FeaturePointSnapshot(id: 3, position: [3, 0, 0])])

        queue.enqueue(first)
        queue.enqueue(second)
        let failed = queue.drain()
        queue.enqueue(third)
        queue.restore(failed)

        XCTAssertEqual(queue.drain(), [first, second, third])
    }

    func testResetDiscardsPendingOperations() {
        let queue = PointSyncQueue()
        queue.enqueue(.remove([1, 2]))

        queue.reset()

        XCTAssertEqual(queue.pendingCount, 0)
    }

    func testRoomEndpointRequiresExpectedPathAndHost() {
        XCTAssertNotNil(RoomServerURL.parseRoomEndpoint("http://10.1.3.59:9527/api/v1/room"))
        XCTAssertNil(RoomServerURL.parseRoomEndpoint("http://10.1.3.59:9527/api/health"))
        XCTAssertNil(RoomServerURL.parseRoomEndpoint("http:///api/v1/room"))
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
}
