//
//  PlaneSyncQueue.swift
//  RoomReconstruction
//

import Foundation

/// Thread-safe, coalescing queue of plane mutations waiting for the next HTTP flush.
final class PlaneSyncQueue {

    private var pendingUpserts: [String: PlaneSnapshot] = [:]
    private var pendingRemovals: Set<String> = []
    private var sentIDs: Set<String> = []
    private var inFlightUpsertIDs: Set<String> = []
    private let lock = NSLock()

    var pendingCount: Int {
        lock.lock()
        defer { lock.unlock() }
        return pendingUpserts.count + pendingRemovals.count
    }

    func enqueueUpsert(_ plane: PlaneSnapshot) {
        lock.lock()
        pendingRemovals.remove(plane.id)
        pendingUpserts[plane.id] = plane
        lock.unlock()
    }

    func enqueueRemove(_ ids: [String], force: Bool = false) {
        lock.lock()
        for id in ids {
            pendingUpserts.removeValue(forKey: id)
            if force || sentIDs.contains(id) || inFlightUpsertIDs.contains(id) {
                pendingRemovals.insert(id)
            }
        }
        lock.unlock()
    }

    func drain() -> [PlaneOp] {
        lock.lock()
        defer { lock.unlock() }

        var ops: [PlaneOp] = []
        if !pendingUpserts.isEmpty {
            let planes = pendingUpserts.values.sorted { $0.id < $1.id }
            inFlightUpsertIDs.formUnion(planes.map(\.id))
            ops.append(.upsert(planes))
        }
        if !pendingRemovals.isEmpty {
            ops.append(.remove(pendingRemovals.sorted()))
        }

        pendingUpserts.removeAll()
        pendingRemovals.removeAll()
        return ops
    }

    func restore(_ failedOps: [PlaneOp]) {
        lock.lock()
        defer { lock.unlock() }

        for op in failedOps {
            switch op.kind {
            case "upsertPlanes":
                for plane in op.planes ?? [] {
                    inFlightUpsertIDs.remove(plane.id)
                    if pendingRemovals.contains(plane.id) {
                        if !sentIDs.contains(plane.id) {
                            pendingRemovals.remove(plane.id)
                        }
                        continue
                    }

                    pendingUpserts[plane.id] = plane
                }
            case "removePlanes":
                for id in op.ids ?? [] {
                    pendingUpserts.removeValue(forKey: id)
                    pendingRemovals.insert(id)
                }
            default:
                break
            }
        }
    }

    func acknowledgeSent(_ ops: [PlaneOp]) {
        lock.lock()
        defer { lock.unlock() }

        for op in ops {
            switch op.kind {
            case "upsertPlanes":
                let ids = (op.planes ?? []).map(\.id)
                inFlightUpsertIDs.subtract(ids)
                sentIDs.formUnion(ids)
            case "removePlanes":
                sentIDs.subtract(op.ids ?? [])
            default:
                break
            }
        }
    }

    func reset() {
        lock.lock()
        pendingUpserts.removeAll()
        pendingRemovals.removeAll()
        sentIDs.removeAll()
        inFlightUpsertIDs.removeAll()
        lock.unlock()
    }
}
