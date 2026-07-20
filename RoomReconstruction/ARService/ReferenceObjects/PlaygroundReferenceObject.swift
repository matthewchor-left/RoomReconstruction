//
//  PlaygroundReferenceObject.swift
//  RoomReconstruction
//

import ARKit

enum PlaygroundReferenceObject {

    static let resourceName = "playground"

    static func load() throws -> ARReferenceObject {
        guard let url = Bundle.main.url(forResource: resourceName, withExtension: "arobject") else {
            throw LoadError.notFound
        }
        return try ARReferenceObject(archiveURL: url)
    }

    enum LoadError: LocalizedError {
        case notFound

        var errorDescription: String? {
            switch self {
            case .notFound:
                return "playground.arobject not found in app bundle"
            }
        }
    }
}
