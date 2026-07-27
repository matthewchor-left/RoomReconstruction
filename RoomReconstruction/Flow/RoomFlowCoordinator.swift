//
//  RoomFlowCoordinator.swift
//  RoomReconstruction
//

import Foundation

enum RoomScene: Equatable {
    case connect
    case home
    case setup
    case live

    var mountsARView: Bool {
        switch self {
        case .connect, .home:
            return false
        case .setup, .live:
            return true
        }
    }
}

enum SetupStage: Equatable, CaseIterable {
    case relocalizing
    case scanning
    case floorSelect
    case screenSelect
    case playingArea
}

enum SetupRunKind: Equatable {
    case create
    case load
}

@MainActor @Observable
final class RoomFlowCoordinator {

    private(set) var scene: RoomScene = .connect
    private(set) var setupStage: SetupStage?
    private(set) var setupRunKind: SetupRunKind?
    private(set) var pendingLoadMapID: String?
    private(set) var showsLegacyScanningUI = false
    private(set) var invalidatedConfirmationStages: Set<SetupStage> = []

    func showLegacyScanning() {
        showsLegacyScanningUI = true
    }

    func dismissLegacyScanning() {
        showsLegacyScanningUI = false
    }

    func connectSucceeded() {
        scene = .home
        showsLegacyScanningUI = false
    }

    func disconnect() {
        scene = .connect
        setupStage = nil
        setupRunKind = nil
        pendingLoadMapID = nil
        invalidatedConfirmationStages = []
    }

    func startCreateSetupRun() {
        scene = .setup
        setupRunKind = .create
        setupStage = .scanning
        invalidatedConfirmationStages = []
    }

    func startLoadedSetupRun(mapID: String) {
        scene = .setup
        setupRunKind = .load
        setupStage = .relocalizing
        pendingLoadMapID = mapID
        invalidatedConfirmationStages = []
    }

    func clearPendingLoadMapID() {
        pendingLoadMapID = nil
    }

    func abortSetupRunToHome() {
        guard scene == .setup else { return }
        scene = .home
        setupStage = nil
        setupRunKind = nil
        pendingLoadMapID = nil
        invalidatedConfirmationStages = []
    }

    func advanceSetupStage() {
        guard scene == .setup,
              let currentStage = setupStage,
              let runKind = setupRunKind,
              let nextStage = Self.nextStage(after: currentStage, runKind: runKind)
        else { return }

        setupStage = nextStage
    }

    func goBackInSetup() {
        guard scene == .setup,
              let currentStage = setupStage,
              let runKind = setupRunKind,
              let previousStage = Self.previousStage(before: currentStage, runKind: runKind)
        else { return }

        invalidatedConfirmationStages.formUnion(
            Self.stagesAfter(previousStage, runKind: runKind)
        )
        setupStage = previousStage
    }

    func canGoBackInSetup() -> Bool {
        guard scene == .setup,
              let currentStage = setupStage,
              let runKind = setupRunKind
        else { return false }

        return Self.previousStage(before: currentStage, runKind: runKind) != nil
    }

    func enterLive() {
        guard scene == .setup, setupStage == .playingArea else { return }

        scene = .live
        setupStage = nil
        setupRunKind = nil
        invalidatedConfirmationStages = []
    }

    private static func stages(for runKind: SetupRunKind) -> [SetupStage] {
        switch runKind {
        case .create:
            return [.scanning, .floorSelect, .screenSelect, .playingArea]
        case .load:
            return [.relocalizing, .floorSelect, .screenSelect, .playingArea]
        }
    }

    private static func nextStage(after stage: SetupStage, runKind: SetupRunKind) -> SetupStage? {
        let orderedStages = stages(for: runKind)
        guard let index = orderedStages.firstIndex(of: stage),
              index + 1 < orderedStages.count
        else { return nil }

        return orderedStages[index + 1]
    }

    private static func previousStage(before stage: SetupStage, runKind: SetupRunKind) -> SetupStage? {
        let orderedStages = stages(for: runKind)
        guard let index = orderedStages.firstIndex(of: stage), index > 0 else { return nil }

        return orderedStages[index - 1]
    }

    private static func stagesAfter(_ stage: SetupStage, runKind: SetupRunKind) -> [SetupStage] {
        let orderedStages = stages(for: runKind)
        guard let index = orderedStages.firstIndex(of: stage),
              index + 1 < orderedStages.count
        else { return [] }

        return Array(orderedStages[(index + 1)...])
    }
}
