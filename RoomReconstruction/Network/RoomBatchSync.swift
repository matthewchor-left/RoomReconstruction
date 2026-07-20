//
//  RoomBatchSync.swift
//  RoomReconstruction
//

import ARKit
import Foundation
import Observation

@Observable
final class RoomBatchSync {

    static let defaultRemoteURL = "http://10.1.3.59:9527/api/v1/room"
    static let defaultFlushInterval: TimeInterval = 8

    var remoteURLString = defaultRemoteURL
    var autoFlushEnabled = true
    var flushInterval = defaultFlushInterval

    private(set) var lastSyncDate: Date?
    private(set) var lastSyncError: String?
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

    func flush(container: ARServiceContainer) async {
        guard !isSyncing else { return }
        guard let url = URL(string: remoteURLString.trimmingCharacters(in: .whitespacesAndNewlines)) else {
            lastSyncError = "Invalid remote URL"
            return
        }

        isSyncing = true
        defer { isSyncing = false }

        let batch = container.makeRoomBatch()
        do {
            try await uploader.post(batch, to: url)
            container.featurePointCloud.acknowledgeSent(pointOps: batch.pointOps)
            lastSyncDate = Date()
            lastSyncError = nil
        } catch {
            lastSyncError = error.localizedDescription
        }
    }
}
