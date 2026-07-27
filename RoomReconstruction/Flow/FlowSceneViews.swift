//
//  FlowSceneViews.swift
//  RoomReconstruction
//

import SwiftUI

struct FlowConnectView: View {
    let onConnected: (String) -> Void

    var body: some View {
        ServerPairingView(
            allowsDismiss: false,
            onConnected: onConnected,
            onDismiss: {},
            onPairingEnded: {}
        )
    }
}

struct FlowHomeView: View {
    let serverURL: String
    let listSavedMaps: () throws -> [RoomMapManifest]
    let onCreateNewMap: () -> Void
    let onLoadMap: (String) -> Void
    let onDisconnect: () -> Void
    let onOpenLegacy: () -> Void

    @State private var showLoadMapSheet = false
    @State private var savedMaps: [RoomMapManifest] = []
    @State private var mapPendingLoad: RoomMapManifest?
    @State private var showLoadConfirm = false
    @State private var listMapsError: String?

    var body: some View {
        VStack(spacing: 24) {
            Text("Home")
                .font(.largeTitle.bold())

            VStack(alignment: .leading, spacing: 8) {
                Text("Connected to")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)

                Text(serverURL)
                    .font(.caption.monospaced())
                    .foregroundStyle(.primary)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(16)
            .background(.ultraThinMaterial)
            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))

            Button("Create new map", action: onCreateNewMap)
                .buttonStyle(.borderedProminent)
                .frame(maxWidth: .infinity)

            Button("Load saved map") {
                listMapsError = nil
                refreshSavedMaps()
                showLoadMapSheet = true
            }
            .buttonStyle(.bordered)
            .frame(maxWidth: .infinity)

            Button("Disconnect", role: .destructive, action: onDisconnect)
                .buttonStyle(.bordered)
                .frame(maxWidth: .infinity)

            if let listMapsError {
                Text(listMapsError)
                    .font(.caption)
                    .foregroundStyle(.red)
                    .multilineTextAlignment(.center)
            }

            Spacer()

            Button("Open legacy scanning UI", action: onOpenLegacy)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .padding()
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(.systemBackground))
        .sheet(isPresented: $showLoadMapSheet) {
            LoadRoomMapSheet(
                maps: savedMaps,
                onLoad: { map in
                    showLoadMapSheet = false
                    mapPendingLoad = map
                    showLoadConfirm = true
                },
                onCancel: {
                    showLoadMapSheet = false
                }
            )
        }
        .confirmationDialog(
            "Load saved map?",
            isPresented: $showLoadConfirm,
            presenting: mapPendingLoad
        ) { map in
            Button("Load \"\(map.displayName)\"", role: .destructive) {
                mapPendingLoad = nil
                onLoadMap(map.id)
            }
            Button("Cancel", role: .cancel) {
                mapPendingLoad = nil
            }
        } message: { map in
            Text("This starts a loaded setup run and relocalizes ARKit from \"\(map.displayName)\".")
        }
    }

    private func refreshSavedMaps() {
        do {
            savedMaps = try listSavedMaps()
        } catch {
            savedMaps = []
            listMapsError = error.localizedDescription
        }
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
