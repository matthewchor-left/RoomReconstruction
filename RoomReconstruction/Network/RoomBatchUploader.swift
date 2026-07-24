//
//  RoomBatchUploader.swift
//  RoomReconstruction
//

import Foundation

enum RoomBatchUploadError: LocalizedError {
    case badStatus(Int)
    case rejectedByServer

    var errorDescription: String? {
        switch self {
        case .badStatus(let code):
            return "Server returned HTTP \(code)"
        case .rejectedByServer:
            return "Server rejected the room update"
        }
    }
}

struct RoomBatchPostResponse: Decodable, Equatable {
    let ok: Bool
    let isRegisterScenePresented: Bool

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        ok = try container.decode(Bool.self, forKey: .ok)
        isRegisterScenePresented = try container.decodeIfPresent(Bool.self, forKey: .isRegisterScenePresented) ?? false
    }

    private enum CodingKeys: String, CodingKey {
        case ok
        case isRegisterScenePresented
    }
}

struct RoomBatchUploader {
    private static let requestTimeout: TimeInterval = 10

    private let encoder: JSONEncoder = {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        return encoder
    }()

    func verifyHealth(at url: URL) async throws {
        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        request.timeoutInterval = Self.requestTimeout

        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse else {
            throw URLError(.badServerResponse)
        }
        guard (200 ... 299).contains(http.statusCode) else {
            throw RoomBatchUploadError.badStatus(http.statusCode)
        }

        if let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
           let ok = json["ok"] as? Bool,
           !ok {
            throw URLError(.badServerResponse)
        }
    }

    func invokeBetaValueEstimator(at url: URL) async throws {
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.timeoutInterval = Self.requestTimeout
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")

        let (_, response) = try await URLSession.shared.upload(for: request, from: Data("{}".utf8))
        try validate(response)
    }

    func post(_ batch: RoomBatch, to url: URL) async throws -> RoomBatchPostResponse {
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.timeoutInterval = Self.requestTimeout
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")

        let body = try encoder.encode(batch)
        let (data, response) = try await URLSession.shared.upload(for: request, from: body)

        try validate(response)
        let responseBody = try JSONDecoder().decode(RoomBatchPostResponse.self, from: data)
        guard responseBody.ok else {
            throw RoomBatchUploadError.rejectedByServer
        }
        return responseBody
    }

    private func validate(_ response: URLResponse) throws {
        guard let http = response as? HTTPURLResponse else {
            throw URLError(.badServerResponse)
        }
        guard (200 ... 299).contains(http.statusCode) else {
            throw RoomBatchUploadError.badStatus(http.statusCode)
        }
    }
}
