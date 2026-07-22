//
//  RoomBatchSync.swift
//  RoomReconstruction
//

import ARKit
import Foundation
import Observation

@Observable
final class RoomBatchSync {

    static let defaultFlushInterval: TimeInterval = 1

    var remoteURLString = ""
    var autoFlushEnabled = true
    var flushInterval = defaultFlushInterval

    private(set) var lastSyncDate: Date?
    private(set) var lastSyncError: String?
    private(set) var lastSyncLog: RoomBatchSyncLog?
    private(set) var isSyncing = false

    private let uploader = RoomBatchUploader()
    private var flushTask: Task<Void, Never>?

    func start(with container: ARServiceContainer) {
        stop()
        flushTask = Task { [weak self, weak container] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(self?.flushInterval ?? Self.defaultFlushInterval))
                guard let self, self.autoFlushEnabled, let container else { continue }
                await self.flush(container: container)
            }
        }
    }

    func stop() {
        flushTask?.cancel()
        flushTask = nil
    }

    func verifyConnection(roomURLString: String) async throws {
        let trimmed = roomURLString.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let roomURL = RoomServerURL.parseRoomEndpoint(trimmed) else {
            throw RoomBatchSyncError.invalidRoomURL
        }
        guard let healthURL = RoomServerURL.healthURL(for: roomURL) else {
            throw RoomBatchSyncError.invalidRoomURL
        }
        do {
            try await uploader.verifyHealth(at: healthURL)
        } catch {
            throw RoomBatchSyncError.healthCheckFailed(url: healthURL, underlying: error)
        }
    }

    func flush(container: ARServiceContainer) async {
        guard !isSyncing else { return }
        guard let url = URL(string: remoteURLString.trimmingCharacters(in: .whitespacesAndNewlines)) else {
            lastSyncError = "Invalid remote URL"
            return
        }

        isSyncing = true
        defer { isSyncing = false }

        let batch = container.makeRoomBatch()
        let sentBefore = container.featurePointCloud.sentWorldPointCount
        let syncLog = RoomBatchSyncLog.make(from: batch, totalSentWorldPointCount: sentBefore)
        print("[RoomSync] sending \(syncLog.logLine)")

        do {
            try await uploader.post(batch, to: url)
            container.featurePointCloud.acknowledgeSent(pointOps: batch.pointOps)
            let sentAfter = container.featurePointCloud.sentWorldPointCount
            let completedLog = RoomBatchSyncLog.make(from: batch, totalSentWorldPointCount: sentAfter)
            lastSyncLog = completedLog
            print("[RoomSync] success \(completedLog.logLine)")
            lastSyncDate = Date()
            lastSyncError = nil
        } catch {
            lastSyncError = error.localizedDescription
            print("[RoomSync] failed seq=\(batch.sequence) error=\(error.localizedDescription)")
        }
    }
}

enum RoomBatchSyncError: LocalizedError {
    case invalidRoomURL
    case healthCheckFailed(url: URL, underlying: Error)

    var errorDescription: String? {
        switch self {
        case .invalidRoomURL:
            return "QR code must contain a room server URL like http://<your-computer-ip>:9527/api/v1/room"
        case .healthCheckFailed(let url, let underlying):
            if let urlError = underlying as? URLError, urlError.code == .timedOut {
                return "Could not reach \(url.absoluteString). Check same Wi-Fi, Mac firewall, and iOS Settings → Privacy → Local Network."
            }
            return "Could not reach \(url.absoluteString). \(underlying.localizedDescription)"
        }
    }
}
