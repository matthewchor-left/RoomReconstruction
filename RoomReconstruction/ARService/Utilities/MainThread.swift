//
//  MainThread.swift
//  RoomReconstruction
//

import Foundation

enum MainThread {
    static func perform(_ block: @escaping () -> Void) {
        if Thread.isMainThread {
            block()
        } else {
            DispatchQueue.main.async(execute: block)
        }
    }
}
