//
//  ScreenSelectionModel.swift
//  RoomReconstruction
//

import Foundation

enum ScreenHighlightRole: Equatable {
    case none
    case candidate
    case confirmed
}

/// Pure screen plane selection state for the setup screen-select stage.
struct ScreenSelectionModel: Equatable {
    private(set) var candidateScreenID: UUID?
    private(set) var confirmedScreenID: UUID?

    var hasConfirmedScreen: Bool {
        confirmedScreenID != nil
    }

    var hasScreenCandidate: Bool {
        candidateScreenID != nil
    }

    mutating func selectCandidate(_ id: UUID) {
        candidateScreenID = id
    }

    @discardableResult
    mutating func confirmScreen() -> UUID? {
        guard let candidate = candidateScreenID else { return nil }
        confirmedScreenID = candidate
        return candidate
    }

    mutating func clearConfirmation() {
        confirmedScreenID = nil
    }

    mutating func clearSelection() {
        confirmedScreenID = nil
        candidateScreenID = nil
    }

    mutating func handleRemovedPlane(_ id: UUID) {
        if candidateScreenID == id {
            candidateScreenID = nil
        }
        if confirmedScreenID == id {
            confirmedScreenID = nil
        }
    }

    func highlightRole(for planeID: UUID) -> ScreenHighlightRole {
        if planeID == confirmedScreenID {
            return .confirmed
        }
        if confirmedScreenID == nil, planeID == candidateScreenID {
            return .candidate
        }
        return .none
    }
}
