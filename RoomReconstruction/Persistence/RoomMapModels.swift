//
//  RoomMapModels.swift
//  RoomReconstruction
//

import Foundation

struct SavedRoomMapState: Codable, Equatable {
    static let currentFormatVersion = 1

    let formatVersion: Int
    let savedAt: TimeInterval
    let worldMappingStatus: String
    let trackingState: String
    let planes: [PlaneSnapshot]
    let worldPoints: [FeaturePointSnapshot]
    let playingArea: PlayingAreaSnapshot
    let playground: PlaygroundSnapshot
    let screen: ScreenSnapshot
}

struct RoomMapManifest: Codable, Equatable, Identifiable {
    let id: String
    let displayName: String
    let createdAt: TimeInterval
    let formatVersion: Int
}

struct RoomMapIndex: Codable, Equatable {
    var maps: [RoomMapManifest]
}

struct RoomMapSnapshot {
    let worldMapData: Data
    let state: SavedRoomMapState
}

enum RoomMapLoadError: LocalizedError {
    case notFound
    case arSessionUnavailable
    case worldMapCorrupt
    case unsupportedFormat(Int)
    case syncFailed(String)

    var errorDescription: String? {
        switch self {
        case .notFound:
            return "Saved map was not found."
        case .arSessionUnavailable:
            return "AR session is not running."
        case .worldMapCorrupt:
            return "Saved world map data is invalid."
        case .unsupportedFormat(let version):
            return "Unsupported map format version \(version)."
        case .syncFailed(let detail):
            return "Could not sync loaded map to Unity: \(detail)"
        }
    }
}

enum RoomMapSaveError: LocalizedError {
    case arSessionUnavailable
    case trackingNotReady
    case worldMapUnavailable(String)
    case invalidName
    case writeFailed(String)

    var errorDescription: String? {
        switch self {
        case .arSessionUnavailable:
            return "AR session is not running."
        case .trackingNotReady:
            return "Wait until tracking is normal and the world map is fully mapped before saving."
        case .worldMapUnavailable(let detail):
            return "Could not capture world map: \(detail)"
        case .invalidName:
            return "Enter a name for this map."
        case .writeFailed(let detail):
            return "Could not save map: \(detail)"
        }
    }
}

enum RoomMapNameFormatter {

    static func defaultName(date: Date = .now) -> String {
        let formatter = DateFormatter()
        formatter.dateStyle = .medium
        formatter.timeStyle = .short
        return formatter.string(from: date)
    }

    static func sanitized(_ raw: String) -> String? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        return trimmed
    }
}
