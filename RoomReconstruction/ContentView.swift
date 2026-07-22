//
//  ContentView.swift
//  RoomReconstruction
//

import SwiftUI

private enum AppPhase {
    case pairing
    case scanning
}

struct ContentView: View {

    @State private var arServiceContainer = ARServiceContainer()
    @State private var phase: AppPhase = .pairing

    var body: some View {
        switch phase {
        case .pairing:
            ServerPairingView { roomURL in
                arServiceContainer.roomBatchSync.remoteURLString = roomURL
                phase = .scanning
            }
        case .scanning:
            ScanningView(arServiceContainer: arServiceContainer) {
                arServiceContainer.roomBatchSync.stop()
                phase = .pairing
            }
        }
    }
}

#Preview {
    ContentView()
}
