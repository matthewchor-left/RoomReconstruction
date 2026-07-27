//
//  FloorSelectionModel.swift
//  RoomReconstruction
//

import Foundation

enum FloorHighlightRole: Equatable {
    case none
    case suggested
    case candidate
    case confirmed
}

/// Pure floor selection state: suggested highlight, operator candidate, and confirmed floor.
struct FloorSelectionModel: Equatable {
    private(set) var suggestedFloorID: UUID?
    private(set) var operatorSelectedFloorID: UUID?
    private(set) var confirmedFloorID: UUID?

    var candidateFloorID: UUID? {
        operatorSelectedFloorID ?? suggestedFloorID
    }

    var hasConfirmedFloor: Bool {
        confirmedFloorID != nil
    }

    var hasFloorCandidate: Bool {
        candidateFloorID != nil
    }

    mutating func updateSuggested(_ id: UUID?) {
        suggestedFloorID = id
    }

    mutating func selectCandidate(_ id: UUID) {
        operatorSelectedFloorID = id
    }

    mutating func clearCandidateSelection() {
        operatorSelectedFloorID = nil
    }

    @discardableResult
    mutating func confirmFloor() -> UUID? {
        guard let candidate = candidateFloorID else { return nil }
        confirmedFloorID = candidate
        return candidate
    }

    mutating func clearConfirmation() {
        confirmedFloorID = nil
    }

    mutating func handleRemovedPlane(_ id: UUID) {
        if suggestedFloorID == id {
            suggestedFloorID = nil
        }
        if operatorSelectedFloorID == id {
            operatorSelectedFloorID = nil
        }
        if confirmedFloorID == id {
            confirmedFloorID = nil
        }
    }

    func highlightRole(for planeID: UUID) -> FloorHighlightRole {
        if planeID == confirmedFloorID {
            return .confirmed
        }
        if operatorSelectedFloorID == nil, planeID == suggestedFloorID {
            return .suggested
        }
        if confirmedFloorID == nil, planeID == candidateFloorID {
            return .candidate
        }
        return .none
    }

    func isSelectedFloorForSync(planeID: UUID) -> Bool {
        planeID == confirmedFloorID
    }
}
