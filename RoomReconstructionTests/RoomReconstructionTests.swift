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
}
