//
//  ContentView.swift
//  RoomReconstruction
//

import SwiftUI

struct ContentView: View {

    @Environment(\.scenePhase) private var scenePhase
    @State private var arServiceContainer = ARServiceContainer()
    @State private var showPairing = false

    var body: some View {
        ScanningView(
            arServiceContainer: arServiceContainer,
            onConnect: { showPairing = true },
            onDisconnect: disconnectFromServer
        )
        .fullScreenCover(isPresented: $showPairing) {
            ServerPairingView(
                onConnected: { roomURL in
                    arServiceContainer.roomBatchSync.remoteURLString = roomURL
                    arServiceContainer.roomBatchSync.autoFlushEnabled = true
                    showPairing = false
                },
                onDismiss: { showPairing = false }
            )
        }
        .onChange(of: showPairing) { _, isPresented in
            if isPresented {
                arServiceContainer.pauseForExternalCamera()
            } else {
                arServiceContainer.resumeAfterExternalCamera()
            }
        }
        .onChange(of: scenePhase) { _, newPhase in
            guard !showPairing else { return }
            switch newPhase {
            case .active:
                arServiceContainer.resumeAfterExternalCamera()
            case .background, .inactive:
                arServiceContainer.pauseForExternalCamera()
            @unknown default:
                break
            }
        }
    }

    private func disconnectFromServer() {
        arServiceContainer.roomBatchSync.remoteURLString = ""
        arServiceContainer.roomBatchSync.autoFlushEnabled = false
    }
}

#Preview {
    ContentView()
}
