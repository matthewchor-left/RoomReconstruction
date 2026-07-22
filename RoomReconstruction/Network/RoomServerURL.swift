//
//  RoomServerURL.swift
//  RoomReconstruction
//

import Foundation

enum RoomServerURL {

    static func parseRoomEndpoint(_ raw: String) -> URL? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let url = URL(string: trimmed),
              let scheme = url.scheme?.lowercased(),
              scheme == "http" || scheme == "https",
              let host = url.host,
              !host.isEmpty
        else {
            return nil
        }

        let normalizedPath = url.path.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        guard normalizedPath == "api/v1/room" else {
            return nil
        }

        return url
    }

    static func healthURL(for roomURL: URL) -> URL? {
        replacingPath(of: roomURL, with: "/api/health")
    }

    static func betaCalibrationURL(for roomURL: URL) -> URL? {
        replacingPath(of: roomURL, with: "/api/v1/beta-calibration")
    }

    private static func replacingPath(of roomURL: URL, with path: String) -> URL? {
        guard var components = URLComponents(url: roomURL, resolvingAgainstBaseURL: false) else {
            return nil
        }
        components.path = path
        components.query = nil
        components.fragment = nil
        return components.url
    }
}
