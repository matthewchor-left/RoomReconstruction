//
//  ContentView.swift
//  RoomReconstruction
//

import SwiftUI

private enum AppPhase: Equatable {
    case pairing
    case scanning
}

struct ContentView: View {

    @Environment(\.scenePhase) private var scenePhase
    @State private var arServiceContainer = ARServiceContainer()
    @State private var phase: AppPhase = .pairing

    var body: some View {
        Group {
            switch phase {
        case .pairing:
            ServerPairingView { roomURL in
                arServiceContainer.roomBatchSync.remoteURLString = roomURL
                phase = .scanning
            }
        case .scanning:
            ScanningView(arServiceContainer: arServiceContainer) {
                arServiceContainer.stop()
                phase = .pairing
            }
        }
        }
        .onChange(of: scenePhase) { _, newPhase in
            guard newPhase != .active, phase == .scanning else { return }
            arServiceContainer.stop()
            phase = .pairing
        }
    }
}

#Preview {
    ContentView()
}
