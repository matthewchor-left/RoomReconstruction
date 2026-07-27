//
//  ARViewContainer.swift
//  RoomReconstruction
//

import RealityKit
import SwiftUI

/// SwiftUI wrapper around `ARView` that hosts AR services.
struct ARViewContainer: UIViewRepresentable {

    let arServiceContainer: ARServiceContainer
    var onTap: ((CGPoint) -> Void)?

    func makeCoordinator() -> Coordinator {
        Coordinator(container: arServiceContainer)
    }

    func makeUIView(context: Context) -> ARView {
        let arView = ARView(frame: .zero)
        context.coordinator.arView = arView
        let tap = UITapGestureRecognizer(
            target: context.coordinator,
            action: #selector(Coordinator.handleTap(_:))
        )
        arView.addGestureRecognizer(tap)
        context.coordinator.container.start(in: arView)
        return arView
    }

    func updateUIView(_ uiView: ARView, context: Context) {
        context.coordinator.onTap = onTap
    }

    static func dismantleUIView(_ uiView: ARView, coordinator: Coordinator) {
        coordinator.container.stop()
        coordinator.arView = nil
    }

    final class Coordinator {
        let container: ARServiceContainer
        weak var arView: ARView?
        var onTap: ((CGPoint) -> Void)?

        init(container: ARServiceContainer) {
            self.container = container
        }

        @objc func handleTap(_ recognizer: UITapGestureRecognizer) {
            guard recognizer.state == .ended,
                  let arView,
                  let onTap else { return }
            onTap(recognizer.location(in: arView))
        }
    }
}
