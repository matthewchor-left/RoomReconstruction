//
//  ARWorldMapArchive.swift
//  RoomReconstruction
//

import ARKit
import Foundation

enum ARWorldMapArchive {

    static func capture(from session: ARSession) async throws -> (ARWorldMap, Data) {
        try await withCheckedThrowingContinuation { continuation in
            session.getCurrentWorldMap { worldMap, error in
                if let error {
                    continuation.resume(throwing: RoomMapSaveError.worldMapUnavailable(error.localizedDescription))
                    return
                }
                guard let worldMap else {
                    continuation.resume(throwing: RoomMapSaveError.worldMapUnavailable("no map returned"))
                    return
                }

                do {
                    let data = try NSKeyedArchiver.archivedData(
                        withRootObject: worldMap,
                        requiringSecureCoding: true
                    )
                    continuation.resume(returning: (worldMap, data))
                } catch {
                    continuation.resume(throwing: RoomMapSaveError.worldMapUnavailable(error.localizedDescription))
                }
            }
        }
    }

    static func unarchive(_ data: Data) throws -> ARWorldMap {
        guard let worldMap = try NSKeyedUnarchiver.unarchivedObject(ofClass: ARWorldMap.self, from: data) else {
            throw RoomMapLoadError.worldMapCorrupt
        }
        return worldMap
    }
}
