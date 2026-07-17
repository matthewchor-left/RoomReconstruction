//
//  PlaygroundReferenceImage.swift
//  FloorDetection
//

import ARKit
import UIKit

enum PlaygroundReferenceImage {

    static let resourceName = "playground"
    static let fileExtension = "png"

    /// Real-world width of the printed marker in meters.
    /// Measure the physical image width and update this value for accurate distance.
    static let physicalWidthMeters: CGFloat = 0.071

    static func load() -> ARReferenceImage? {
        guard let url = Bundle.main.url(forResource: resourceName, withExtension: fileExtension),
              let image = UIImage(contentsOfFile: url.path),
              let cgImage = image.cgImage else {
            return nil
        }

        let referenceImage = ARReferenceImage(
            cgImage,
            orientation: image.imageOrientation.toCGImagePropertyOrientation(),
            physicalWidth: physicalWidthMeters
        )
        referenceImage.name = resourceName
        return referenceImage
    }

    static func loadUIImage() -> UIImage? {
        guard let url = Bundle.main.url(forResource: resourceName, withExtension: fileExtension) else {
            return nil
        }
        return UIImage(contentsOfFile: url.path)
    }

    static func validate(
        _ referenceImage: ARReferenceImage,
        completion: @escaping (Error?) -> Void
    ) {
        referenceImage.validate(completionHandler: completion)
    }
}

private extension UIImage.Orientation {
    func toCGImagePropertyOrientation() -> CGImagePropertyOrientation {
        switch self {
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
}
