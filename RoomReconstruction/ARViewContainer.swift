//
//  ARViewContainer.swift
//  RoomReconstruction
//

import RealityKit
import SwiftUI

/// SwiftUI wrapper around `ARView` that hosts AR services.
struct ARViewContainer: UIViewRepresentable {

    let arServiceContainer: ARServiceContainer

    func makeCoordinator() -> Coordinator {
        Coordinator(container: arServiceContainer)
    }

    func makeUIView(context: Context) -> ARView {
        let arView = ARView(frame: .zero)
        context.coordinator.container.start(in: arView)
        return arView
    }

    func updateUIView(_ uiView: ARView, context: Context) {}

    static func dismantleUIView(_ uiView: ARView, coordinator: Coordinator) {
        coordinator.container.stop()
    }

    final class Coordinator {
        let container: ARServiceContainer

        init(container: ARServiceContainer) {
            self.container = container
        }
    }
}
