//
//  RoomMapStore.swift
//  RoomReconstruction
//

import Foundation

struct RoomMapStore {

    private let baseURL: URL
    private let fileManager: FileManager
    private let encoder: JSONEncoder = {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return encoder
    }()

    private let decoder = JSONDecoder()

    init(baseURL: URL? = nil, fileManager: FileManager = .default) {
        self.fileManager = fileManager
        if let baseURL {
            self.baseURL = baseURL
        } else {
            let appSupport = fileManager.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            self.baseURL = appSupport.appendingPathComponent("RoomMaps", isDirectory: true)
        }
    }

    func listMaps() throws -> [RoomMapManifest] {
        let indexed = try loadIndex().maps
        let indexedByID = Dictionary(uniqueKeysWithValues: indexed.map { ($0.id, $0) })
        let directories = try? fileManager.contentsOfDirectory(
            at: baseURL,
            includingPropertiesForKeys: [.isDirectoryKey],
            options: [.skipsHiddenFiles]
        )
        let onDisk = (directories ?? []).compactMap { directory -> RoomMapManifest? in
            guard directory.pathExtension != "tmp",
                  let values = try? directory.resourceValues(forKeys: [.isDirectoryKey]),
                  values.isDirectory == true,
                  let data = try? Data(contentsOf: directory.appendingPathComponent("manifest.json"))
            else {
                return nil
            }
            return try? decoder.decode(RoomMapManifest.self, from: data)
        }
        var manifests = indexedByID
        for manifest in onDisk {
            manifests[manifest.id] = manifest
        }
        return manifests.values.sorted { $0.createdAt > $1.createdAt }
    }

    func load(id: String) throws -> (manifest: RoomMapManifest, snapshot: RoomMapSnapshot) {
        let mapURL = baseURL.appendingPathComponent(id, isDirectory: true)
        guard fileManager.fileExists(atPath: mapURL.path) else {
            throw RoomMapLoadError.notFound
        }

        let manifest = try decoder.decode(
            RoomMapManifest.self,
            from: Data(contentsOf: mapURL.appendingPathComponent("manifest.json"))
        )
        let state = try decoder.decode(
            SavedRoomMapState.self,
            from: Data(contentsOf: mapURL.appendingPathComponent("state.json"))
        )
        guard state.formatVersion == SavedRoomMapState.currentFormatVersion else {
            throw RoomMapLoadError.unsupportedFormat(state.formatVersion)
        }

        let worldMapData = try Data(contentsOf: mapURL.appendingPathComponent("worldmap.data"))
        return (manifest, RoomMapSnapshot(worldMapData: worldMapData, state: state))
    }

    @discardableResult
    func save(displayName: String, snapshot: RoomMapSnapshot) throws -> RoomMapManifest {
        guard let name = RoomMapNameFormatter.sanitized(displayName) else {
            throw RoomMapSaveError.invalidName
        }

        try fileManager.createDirectory(at: baseURL, withIntermediateDirectories: true)

        let mapID = UUID().uuidString.lowercased()
        let mapURL = baseURL.appendingPathComponent(mapID, isDirectory: true)
        let tempURL = baseURL.appendingPathComponent("\(mapID).tmp", isDirectory: true)

        if fileManager.fileExists(atPath: tempURL.path) {
            try fileManager.removeItem(at: tempURL)
        }
        try fileManager.createDirectory(at: tempURL, withIntermediateDirectories: true)

        let manifest = RoomMapManifest(
            id: mapID,
            displayName: name,
            createdAt: snapshot.state.savedAt,
            formatVersion: snapshot.state.formatVersion
        )

        do {
            try encoder.encode(manifest).write(to: tempURL.appendingPathComponent("manifest.json"))
            try encoder.encode(snapshot.state).write(to: tempURL.appendingPathComponent("state.json"))
            try snapshot.worldMapData.write(to: tempURL.appendingPathComponent("worldmap.data"))

            if fileManager.fileExists(atPath: mapURL.path) {
                try fileManager.removeItem(at: mapURL)
            }
            try fileManager.moveItem(at: tempURL, to: mapURL)

            var index = (try? loadIndex()) ?? RoomMapIndex(maps: [])
            index.maps.append(manifest)
            try saveIndex(index)
            return manifest
        } catch {
            try? fileManager.removeItem(at: tempURL)
            throw RoomMapSaveError.writeFailed(error.localizedDescription)
        }
    }

    private func loadIndex() throws -> RoomMapIndex {
        let indexURL = baseURL.appendingPathComponent("index.json")
        guard fileManager.fileExists(atPath: indexURL.path) else {
            return RoomMapIndex(maps: [])
        }
        return try decoder.decode(RoomMapIndex.self, from: Data(contentsOf: indexURL))
    }

    private func saveIndex(_ index: RoomMapIndex) throws {
        try encoder.encode(index).write(
            to: baseURL.appendingPathComponent("index.json"),
            options: .atomic
        )
    }
}
