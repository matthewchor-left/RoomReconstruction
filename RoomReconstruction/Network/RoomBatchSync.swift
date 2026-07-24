//
//  RoomBatchSync.swift
//  RoomReconstruction
//

import ARKit
import Foundation
import Observation

@Observable
final class RoomBatchSync {

    static let defaultFlushInterval: TimeInterval = 0.5

    var remoteURLString = ""
    var autoFlushEnabled = false

    var isConnected: Bool {
        RoomServerURL.parseRoomEndpoint(remoteURLString) != nil
    }
    var flushInterval = defaultFlushInterval

    private(set) var lastSyncDate: Date?
    private(set) var lastSyncError: String?
    private(set) var lastSyncLog: RoomBatchSyncLog?
    private(set) var isSyncing = false
    private(set) var isInvokingBetaCalibration = false
    private(set) var lastBetaCalibrationRequestDate: Date?
    private(set) var lastBetaCalibrationError: String?

    private let uploader = RoomBatchUploader()
    private var flushTask: Task<Void, Never>?

    func start(with container: ARServiceContainer) {
        stop()
        flushTask = Task { [weak self, weak container] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(self?.flushInterval ?? Self.defaultFlushInterval))
                guard let self, self.autoFlushEnabled, self.isConnected, let container else { continue }
                await self.flush(container: container)
            }
        }
    }

    func stop() {
        flushTask?.cancel()
        flushTask = nil
    }

    static func verifyConnection(roomURL: URL) async throws {
        guard let healthURL = RoomServerURL.healthURL(for: roomURL) else {
            throw RoomBatchSyncError.invalidRoomURL
        }
        do {
            try await RoomBatchUploader().verifyHealth(at: healthURL)
        } catch {
            throw RoomBatchSyncError.healthCheckFailed(url: healthURL, underlying: error)
        }
    }

    func invokeBetaValueEstimator() async {
        guard !isInvokingBetaCalibration else { return }
        guard let roomURL = RoomServerURL.parseRoomEndpoint(remoteURLString),
              let calibrationURL = RoomServerURL.betaCalibrationURL(for: roomURL)
        else {
            lastBetaCalibrationError = "Invalid remote URL"
            return
        }

        isInvokingBetaCalibration = true
        defer { isInvokingBetaCalibration = false }

        do {
            try await uploader.invokeBetaValueEstimator(at: calibrationURL)
            lastBetaCalibrationRequestDate = Date()
            lastBetaCalibrationError = nil
            print("[RoomSync] beta calibration requested")
        } catch {
            lastBetaCalibrationError = error.localizedDescription
            print("[RoomSync] beta calibration request failed: \(error.localizedDescription)")
        }
    }

    func flush(container: ARServiceContainer) async {
        guard !isSyncing else { return }
        guard !container.isRestoringMap else { return }
        guard isConnected, let url = RoomServerURL.parseRoomEndpoint(remoteURLString) else { return }

        isSyncing = true
        defer { isSyncing = false }

        let batch = await MainActor.run {
            container.makeRoomBatch()
        }
        let sentBefore = container.featurePointCloud.sentWorldPointCount
        let syncLog = RoomBatchSyncLog.make(from: batch, totalSentWorldPointCount: sentBefore)
        print("[RoomSync] sending \(syncLog.logLine)")

        do {
            let response = try await uploader.post(batch, to: url)
            guard container.isCurrentSession(batch.sessionId) else { return }
            container.screenDetection.setRegisterScenePresented(response.isRegisterScenePresented)
            container.featurePointCloud.acknowledgeSent(pointOps: batch.pointOps)
            container.planeSyncQueue.acknowledgeSent(batch.planeOps)
            let sentAfter = container.featurePointCloud.sentWorldPointCount
            let completedLog = RoomBatchSyncLog.make(from: batch, totalSentWorldPointCount: sentAfter)
            lastSyncLog = completedLog
            print("[RoomSync] success \(completedLog.logLine)")
            lastSyncDate = Date()
            lastSyncError = nil
        } catch {
            container.restorePointOps(batch.pointOps, for: batch.sessionId)
            container.restorePlaneOps(batch.planeOps, for: batch.sessionId)
            lastSyncError = error.localizedDescription
            print("[RoomSync] failed seq=\(batch.sequence) error=\(error.localizedDescription)")
        }
    }

    func flushBootstrap(_ batch: RoomBatch, container: ARServiceContainer) async throws {
        guard !isSyncing else { return }
        guard isConnected, let url = RoomServerURL.parseRoomEndpoint(remoteURLString) else { return }

        isSyncing = true
        defer { isSyncing = false }

        let syncLog = RoomBatchSyncLog.make(
            from: batch,
            totalSentWorldPointCount: container.featurePointCloud.sentWorldPointCount
        )
        print("[RoomSync] bootstrap \(syncLog.logLine)")

        do {
            let response = try await uploader.post(batch, to: url)
            guard container.isCurrentSession(batch.sessionId) else { return }
            container.screenDetection.setRegisterScenePresented(response.isRegisterScenePresented)
            container.featurePointCloud.acknowledgeSent(pointOps: batch.pointOps)
            container.planeSyncQueue.acknowledgeSent(batch.planeOps)
            let completedLog = RoomBatchSyncLog.make(
                from: batch,
                totalSentWorldPointCount: container.featurePointCloud.sentWorldPointCount
            )
            lastSyncLog = completedLog
            print("[RoomSync] bootstrap success \(completedLog.logLine)")
            lastSyncDate = Date()
            lastSyncError = nil
        } catch {
            container.restorePointOps(batch.pointOps, for: batch.sessionId)
            container.restorePlaneOps(batch.planeOps, for: batch.sessionId)
            throw RoomMapLoadError.syncFailed(error.localizedDescription)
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
