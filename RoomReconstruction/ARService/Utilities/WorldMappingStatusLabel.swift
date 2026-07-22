//
//  WorldMappingStatusLabel.swift
//  RoomReconstruction
//

import ARKit

enum WorldMappingStatusLabel {

    static func protocolValue(_ status: ARFrame.WorldMappingStatus) -> String {
        switch status {
        case .notAvailable:
            return "not_available"
        case .limited:
            return "limited"
        case .extending:
            return "extending"
        case .mapped:
            return "mapped"
        @unknown default:
            return "unknown"
        }
    }

    static func displayValue(_ status: ARFrame.WorldMappingStatus) -> String {
        protocolValue(status).replacingOccurrences(of: "_", with: " ")
    }
}
