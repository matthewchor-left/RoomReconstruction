//
//  AprilTagReferenceImage.swift
//  RoomReconstruction
//

import ARKit
import ImageIO
import UIKit

enum AprilTagReferenceImage {

    static let resourceName = "AprilTag-tag36h11-ID0"
    static let fileExtension = "png"

    /// Seed width for ARKit when `automaticImageScaleEstimationEnabled` is on.
    static let physicalWidth: CGFloat = 0.30

    static func load() throws -> ARReferenceImage {
        guard let url = Bundle.main.url(forResource: resourceName, withExtension: fileExtension),
              let data = try? Data(contentsOf: url),
              let image = UIImage(data: data),
              let cgImage = image.cgImage
        else {
            throw LoadError.notFound
        }

        let referenceImage = ARReferenceImage(
            cgImage,
            orientation: cgImageOrientation(from: image.imageOrientation),
            physicalWidth: physicalWidth
        )
        referenceImage.name = resourceName
        return referenceImage
    }

    private static func cgImageOrientation(from orientation: UIImage.Orientation) -> CGImagePropertyOrientation {
        switch orientation {
        case .up: return .up
        case .down: return .down
        case .left: return .left
        case .right: return .right
        case .upMirrored: return .upMirrored
        case .downMirrored: return .downMirrored
        case .leftMirrored: return .leftMirrored
        case .rightMirrored: return .rightMirrored
        @unknown default: return .up
        }
    }

    enum LoadError: LocalizedError {
        case notFound

        var errorDescription: String? {
            switch self {
            case .notFound:
                return "\(resourceName).\(fileExtension) not found in app bundle"
            }
        }
    }
}
