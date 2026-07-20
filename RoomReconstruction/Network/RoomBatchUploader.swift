//
//  RoomBatchUploader.swift
//  RoomReconstruction
//

import Foundation

enum RoomBatchUploadError: LocalizedError {
    case badStatus(Int)

    var errorDescription: String? {
        switch self {
        case .badStatus(let code):
            return "Server returned HTTP \(code)"
        }
    }
}

struct RoomBatchUploader {
    private let encoder: JSONEncoder = {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        return encoder
    }()

    func post(_ batch: RoomBatch, to url: URL) async throws {
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")

        let body = try encoder.encode(batch)
        let (_, response) = try await URLSession.shared.upload(for: request, from: body)

        guard let http = response as? HTTPURLResponse else {
            throw URLError(.badServerResponse)
        }
        guard (200 ... 299).contains(http.statusCode) else {
            throw RoomBatchUploadError.badStatus(http.statusCode)
        }
    }
}
