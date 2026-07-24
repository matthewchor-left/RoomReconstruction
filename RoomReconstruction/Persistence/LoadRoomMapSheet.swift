//
//  LoadRoomMapSheet.swift
//  RoomReconstruction
//

import SwiftUI

struct LoadRoomMapSheet: View {

    let maps: [RoomMapManifest]
    let onLoad: (RoomMapManifest) -> Void
    let onCancel: () -> Void

    private static let dateFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateStyle = .medium
        formatter.timeStyle = .short
        return formatter
    }()

    var body: some View {
        NavigationStack {
            Group {
                if maps.isEmpty {
                    ContentUnavailableView(
                        "No saved maps",
                        systemImage: "map",
                        description: Text("Save a map first, then load it here.")
                    )
                } else {
                    List(maps) { map in
                        Button {
                            onLoad(map)
                        } label: {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(map.displayName)
                                    .foregroundStyle(.primary)
                                Text(Self.dateFormatter.string(from: Date(timeIntervalSince1970: map.createdAt)))
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                }
            }
            .navigationTitle("Load map")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel", action: onCancel)
                }
            }
        }
        .presentationDetents([.medium, .large])
    }
}
