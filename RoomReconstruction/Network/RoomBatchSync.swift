//
//  RoomBatchSync.swift
//  RoomReconstruction
//

import ARKit
import Foundation
import Observation

@MainActor @Observable
final class RoomBatchSync {

    static let defaultFlushInterval: TimeInterval = 0.2
    static let maximumRetryDelay: TimeInterval = 5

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
    private var idleWaiters: [CheckedContinuation<Void, Never>] = []
    private var consecutiveFailureCount = 0
    private var retryNotBefore: Date?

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

    func waitForIdle() async {
        guard isSyncing else { return }
        await withCheckedContinuation { idleWaiters.append($0) }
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

    func invokeBetaValueEstimator(container: ARServiceContainer) async {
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
            autoFlushEnabled = true
            await flush(container: container, force: true)
        } catch {
            lastBetaCalibrationError = error.localizedDescription
            print("[RoomSync] beta calibration request failed: \(error.localizedDescription)")
        }
    }

    static func retryDelay(for failureCount: Int) -> TimeInterval {
        let exponent = max(0, failureCount - 1)
        return min(0.5 * pow(2, Double(exponent)), maximumRetryDelay)
    }

    func flush(container: ARServiceContainer, force: Bool = false) async {
        guard !isSyncing else { return }
        guard !container.isRestoringMap else { return }
        guard !container.hasPendingLoadedMapState else { return }
        guard isConnected, let url = RoomServerURL.parseRoomEndpoint(remoteURLString) else { return }
        if !force, let retryNotBefore, retryNotBefore > Date() {
            return
        }

        beginSync()
        defer { finishSync() }

        let pendingBootstrap = container.pendingBootstrapBatch
        let batch = pendingBootstrap ?? container.makeRoomBatch()
        let isBootstrap = pendingBootstrap != nil
        await upload(batch, isBootstrap: isBootstrap, to: url, container: container)
    }

    func flushBootstrap(_ batch: RoomBatch, container: ARServiceContainer) async throws {
        await waitForIdle()
        guard isConnected, let url = RoomServerURL.parseRoomEndpoint(remoteURLString) else { return }

        beginSync()
        defer { finishSync() }
        do {
            try await uploadBootstrap(batch, to: url, container: container)
        } catch {
            lastSyncError = error.localizedDescription
            scheduleRetry()
            throw error
        }
    }

    private func beginSync() {
        isSyncing = true
    }

    private func finishSync() {
        isSyncing = false
        let waiters = idleWaiters
        idleWaiters.removeAll()
        waiters.forEach { $0.resume() }
    }

    private func upload(
        _ batch: RoomBatch,
        isBootstrap: Bool,
        to url: URL,
        container: ARServiceContainer
    ) async {
        do {
            try await uploadBootstrap(batch, to: url, container: container)
        } catch {
            if !isBootstrap {
                container.restorePointOps(batch.pointOps, for: batch.sessionId)
                container.restorePlaneOps(batch.planeOps, for: batch.sessionId)
            }
            lastSyncError = error.localizedDescription
            scheduleRetry()
            print("[RoomSync] failed seq=\(batch.sequence) error=\(error.localizedDescription)")
        }
    }

    private func uploadBootstrap(
        _ batch: RoomBatch,
        to url: URL,
        container: ARServiceContainer
    ) async throws {
        let syncLog = RoomBatchSyncLog.make(
            from: batch,
            totalSentWorldPointCount: container.featurePointCloud.sentWorldPointCount
        )
        print("[RoomSync] sending \(syncLog.logLine)")

        let response = try await uploader.post(batch, to: url)
        guard container.isCurrentSession(batch.sessionId) else { return }

        container.screenDetection.setRegisterScenePresented(response.isRegisterScenePresented)
        container.featurePointCloud.acknowledgeSent(pointOps: batch.pointOps)
        container.planeSyncQueue.acknowledgeSent(batch.planeOps)
        container.clearPendingBootstrap(matching: batch)

        let completedLog = RoomBatchSyncLog.make(
            from: batch,
            totalSentWorldPointCount: container.featurePointCloud.sentWorldPointCount
        )
        lastSyncLog = completedLog
        lastSyncDate = Date()
        lastSyncError = nil
        consecutiveFailureCount = 0
        retryNotBefore = nil
        print("[RoomSync] success \(completedLog.logLine)")
    }

    private func scheduleRetry() {
        consecutiveFailureCount += 1
        retryNotBefore = Date().addingTimeInterval(Self.retryDelay(for: consecutiveFailureCount))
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
