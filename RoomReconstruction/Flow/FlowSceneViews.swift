//
//  FlowSceneViews.swift
//  RoomReconstruction
//

import SwiftUI

struct FlowConnectPlaceholderView: View {
    let onOpenLegacy: () -> Void

    var body: some View {
        placeholderScene(
            title: "Connect",
            detail: "QR pairing will be the entry scene in a later phase.",
            actionTitle: "Open legacy scanning UI",
            action: onOpenLegacy
        )
    }
}

struct FlowHomePlaceholderView: View {
    let onOpenLegacy: () -> Void

    var body: some View {
        placeholderScene(
            title: "Home",
            detail: "Create and load actions will live here in a later phase.",
            actionTitle: "Open legacy scanning UI",
            action: onOpenLegacy
        )
    }
}

struct FlowSetupPlaceholderView: View {
    let stage: SetupStage
    let onOpenLegacy: () -> Void

    var body: some View {
        placeholderScene(
            title: "Setup",
            detail: "Current stage: \(stageLabel(stage))",
            actionTitle: "Open legacy scanning UI",
            action: onOpenLegacy
        )
    }
}

struct FlowLivePlaceholderView: View {
    let onOpenLegacy: () -> Void

    var body: some View {
        placeholderScene(
            title: "Live",
            detail: "Continuous sync and save map will live here in a later phase.",
            actionTitle: "Open legacy scanning UI",
            action: onOpenLegacy
        )
    }
}

private func stageLabel(_ stage: SetupStage) -> String {
    switch stage {
    case .relocalizing: "Relocalizing"
    case .scanning: "Scanning"
    case .floorSelect: "Floor select"
    case .screenSelect: "Screen select"
    case .playingArea: "Playing area"
    }
}

private func placeholderScene(
    title: String,
    detail: String,
    actionTitle: String,
    action: @escaping () -> Void
) -> some View {
    VStack(spacing: 16) {
        Text(title)
            .font(.largeTitle.bold())
        Text(detail)
            .font(.body)
            .foregroundStyle(.secondary)
            .multilineTextAlignment(.center)
        Button(actionTitle, action: action)
            .buttonStyle(.borderedProminent)
    }
    .padding()
    .frame(maxWidth: .infinity, maxHeight: .infinity)
    .background(Color(.systemBackground))
}
