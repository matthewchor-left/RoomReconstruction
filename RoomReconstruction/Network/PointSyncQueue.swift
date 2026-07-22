//
//  PointSyncQueue.swift
//  RoomReconstruction
//

import Foundation

/// Thread-safe queue of world-map point mutations waiting for the next HTTP flush.
final class PointSyncQueue {

    private var ops: [PointOp] = []
    private let lock = NSLock()

    var pendingCount: Int {
        lock.lock()
        defer { lock.unlock() }
        return ops.count
    }

    func enqueue(_ op: PointOp) {
        lock.lock()
        ops.append(op)
        lock.unlock()
    }

    func drain() -> [PointOp] {
        lock.lock()
        defer { lock.unlock() }
        let drained = ops
        ops = []
        return drained
    }

    func restore(_ failedOps: [PointOp]) {
        guard !failedOps.isEmpty else { return }
        lock.lock()
        ops = failedOps + ops
        lock.unlock()
    }

    func reset() {
        lock.lock()
        ops.removeAll()
        lock.unlock()
    }
}
