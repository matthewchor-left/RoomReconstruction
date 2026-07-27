//
//  TrackingStateLabel.swift
//  RoomReconstruction
//

import ARKit

enum TrackingStateLabel {

    static func displayValue(_ state: ARCamera.TrackingState?) -> String {
        protocolValue(state).replacingOccurrences(of: "_", with: " ")
    }

    static func protocolValue(_ state: ARCamera.TrackingState?) -> String {
        guard let state else { return "unavailable" }
        switch state {
        case .normal:
            return "normal"
        case .notAvailable:
            return "not_available"
        case .limited(let reason):
            switch reason {
            case .initializing:
                return "limited_initializing"
            case .excessiveMotion:
                return "limited_excessive_motion"
            case .insufficientFeatures:
                return "limited_insufficient_features"
            case .relocalizing:
                return "limited_relocalizing"
            @unknown default:
                return "limited_unknown"
            }
        }
    }
}
