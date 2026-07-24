//
//  PointSyncQueue.swift
//  RoomReconstruction
//

import Foundation

/// Thread-safe, coalescing queue of world-map point mutations waiting for the next HTTP flush.
final class PointSyncQueue {

    private var pendingAdds: [UInt64: FeaturePointSnapshot] = [:]
    private var pendingRemovals: Set<UInt64> = []
    private var sentIDs: Set<UInt64> = []
    private var inFlightAddIDs: Set<UInt64> = []
    private let lock = NSLock()

    var pendingCount: Int {
        lock.lock()
        defer { lock.unlock() }
        return pendingAdds.count + pendingRemovals.count
    }

    var sentCount: Int {
        lock.lock()
        defer { lock.unlock() }
        return sentIDs.count
    }

    func enqueue(_ op: PointOp) {
        lock.lock()
        defer { lock.unlock() }

        switch op.kind {
        case "addPoints":
            for point in op.points ?? [] {
                pendingRemovals.remove(point.id)
                pendingAdds[point.id] = point
            }
        case "removePoints":
            for id in op.ids ?? [] {
                pendingAdds.removeValue(forKey: id)
                if sentIDs.contains(id) || inFlightAddIDs.contains(id) {
                    pendingRemovals.insert(id)
                }
            }
        default:
            break
        }
    }

    func enqueueRemoval(_ ids: [UInt64], force: Bool = false) {
        lock.lock()
        defer { lock.unlock() }

        for id in ids {
            pendingAdds.removeValue(forKey: id)
            if force || sentIDs.contains(id) || inFlightAddIDs.contains(id) {
                pendingRemovals.insert(id)
            }
        }
    }

    func drain() -> [PointOp] {
        lock.lock()
        defer { lock.unlock() }

        var ops: [PointOp] = []
        if !pendingAdds.isEmpty {
            let points = pendingAdds.values.sorted { $0.id < $1.id }
            inFlightAddIDs.formUnion(points.map(\.id))
            ops.append(.add(points))
        }
        if !pendingRemovals.isEmpty {
            ops.append(.remove(pendingRemovals.sorted()))
        }

        pendingAdds.removeAll()
        pendingRemovals.removeAll()
        return ops
    }

    func restore(_ failedOps: [PointOp]) {
        guard !failedOps.isEmpty else { return }
        lock.lock()
        defer { lock.unlock() }

        for op in failedOps {
            switch op.kind {
            case "addPoints":
                for point in op.points ?? [] {
                    inFlightAddIDs.remove(point.id)
                    if pendingRemovals.contains(point.id) {
                        continue
                    }
                    pendingAdds[point.id] = point
                }
            case "removePoints":
                for id in op.ids ?? [] {
                    pendingAdds.removeValue(forKey: id)
                    pendingRemovals.insert(id)
                }
            default:
                break
            }
        }
    }

    func acknowledgeSent(_ ops: [PointOp]) {
        lock.lock()
        defer { lock.unlock() }

        for op in ops {
            switch op.kind {
            case "addPoints":
                let ids = (op.points ?? []).map(\.id)
                inFlightAddIDs.subtract(ids)
                sentIDs.formUnion(ids)
            case "removePoints":
                sentIDs.subtract(op.ids ?? [])
            default:
                break
            }
        }
    }

    func reset() {
        lock.lock()
        pendingAdds.removeAll()
        pendingRemovals.removeAll()
        sentIDs.removeAll()
        inFlightAddIDs.removeAll()
        lock.unlock()
    }
}
