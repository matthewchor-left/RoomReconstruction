//
//  RoomMapBootstrapBuilder.swift
//  RoomReconstruction
//

import Foundation

enum RoomMapBootstrapBuilder {

    static func make(
        sessionId: UUID,
        state: SavedRoomMapState,
        phone: PhoneSnapshot? = nil,
        framePoints: [[Float]] = []
    ) -> RoomBatch {
        let pointOps = state.worldPoints.isEmpty ? [] : [PointOp.add(state.worldPoints)]
        let planeOps = state.planes.isEmpty ? [] : [PlaneOp.upsert(state.planes)]

        return RoomBatch(
            protocolVersion: RoomBatchBuilder.protocolVersion,
            capturedAt: Date().timeIntervalSince1970,
            sessionId: sessionId.uuidString,
            sequence: 1,
            session: SessionSnapshot(
                trackingState: state.trackingState,
                worldMappingStatus: state.worldMappingStatus
            ),
            phone: phone,
            framePoints: framePoints,
            planeOps: planeOps,
            playingArea: state.playingArea,
            objects: ObjectsSnapshot(
                playground: state.playground,
                screen: state.screen
            ),
            pointOps: pointOps
        )
    }
}
