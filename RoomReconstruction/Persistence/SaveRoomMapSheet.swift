//
//  SaveRoomMapSheet.swift
//  RoomReconstruction
//

import SwiftUI

struct SaveRoomMapSheet: View {

    let defaultName: String
    let onSave: (String) -> Void
    let onCancel: () -> Void

    @State private var name: String
    @FocusState private var isNameFocused: Bool

    init(
        defaultName: String,
        onSave: @escaping (String) -> Void,
        onCancel: @escaping () -> Void
    ) {
        self.defaultName = defaultName
        self.onSave = onSave
        self.onCancel = onCancel
        _name = State(initialValue: defaultName)
    }

    var body: some View {
        NavigationStack {
            Form {
                TextField("Map name", text: $name)
                    .focused($isNameFocused)
                    .textInputAutocapitalization(.sentences)
            }
            .navigationTitle("Save map")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel", action: onCancel)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        onSave(name)
                    }
                    .disabled(RoomMapNameFormatter.sanitized(name) == nil)
                }
            }
            .onAppear {
                isNameFocused = true
            }
        }
        .presentationDetents([.medium])
    }
}
