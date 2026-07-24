//
//  ARSessionDelegateMultiplexer.swift
//  RoomReconstruction
//

import ARKit
import Foundation

/// Forwards `ARSessionDelegate` callbacks to multiple feature services.
final class ARSessionDelegateMultiplexer: NSObject, ARSessionDelegate {

    private var handlers: [ARSessionDelegate] = []

    func setHandlers(_ handlers: [ARSessionDelegate]) {
        precondition(Thread.isMainThread)
        self.handlers = handlers
    }

    func session(_ session: ARSession, didAdd anchors: [ARAnchor]) {
        dispatchToMain { $0.session?(session, didAdd: anchors) }
    }

    func session(_ session: ARSession, didUpdate anchors: [ARAnchor]) {
        dispatchToMain { $0.session?(session, didUpdate: anchors) }
    }

    func session(_ session: ARSession, didRemove anchors: [ARAnchor]) {
        dispatchToMain { $0.session?(session, didRemove: anchors) }
    }

    func session(_ session: ARSession, didUpdate frame: ARFrame) {
        dispatchToMain { $0.session?(session, didUpdate: frame) }
    }

    func session(_ session: ARSession, didFailWithError error: Error) {
        dispatchToMain { $0.session?(session, didFailWithError: error) }
    }

    func sessionWasInterrupted(_ session: ARSession) {
        dispatchToMain { $0.sessionWasInterrupted?(session) }
    }

    func sessionInterruptionEnded(_ session: ARSession) {
        dispatchToMain { $0.sessionInterruptionEnded?(session) }
    }

    func session(_ session: ARSession, cameraDidChangeTrackingState camera: ARCamera) {
        dispatchToMain { $0.session?(session, cameraDidChangeTrackingState: camera) }
    }

    private func dispatchToMain(_ callback: @escaping (ARSessionDelegate) -> Void) {
        DispatchQueue.main.async { [weak self] in
            self?.handlers.forEach(callback)
        }
    }
}
