import SwiftUI

struct LayoutView: View {
    var roomsByFloor: [String: [String]]
    var toggleAppearance: () -> Void
    var save: (LayoutChange) -> Bool

    @State private var draft: LayoutDraft?
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        List {
            Section {
                Button("Add floor", systemImage: "plus") { draft = LayoutDraft(isRoom: false) }
                Button("Add room", systemImage: "plus") {
                    draft = LayoutDraft(isRoom: true, floor: floors.first ?? "")
                }
                .disabled(floors.isEmpty)
            } footer: {
                if floors.isEmpty {
                    Text("Create a floor before adding rooms.")
                }
            }

            .listRowBackground(BoopPalette.surface(scheme))

            ForEach(floors, id: \.self) { floor in
                Section {
                    Button {
                        draft = LayoutDraft(isRoom: false, name: floor, previousFloor: floor)
                    } label: {
                        Label("Edit floor", systemImage: "square.stack")
                    }
                    ForEach((roomsByFloor[floor] ?? []).sorted(), id: \.self) { room in
                        Button {
                            draft = LayoutDraft(
                                isRoom: true, name: room, floor: floor, previousFloor: floor, previousRoom: room
                            )
                        } label: {
                            Label(room, systemImage: "door.left.hand.open")
                        }
                    }
                } header: {
                    Text(floor)
                }
                .listRowBackground(BoopPalette.surface(scheme))
            }
        }
        .listStyle(.insetGrouped)
        .sheet(item: $draft) { current in
            LayoutEditor(draft: current, roomsByFloor: roomsByFloor, toggleAppearance: toggleAppearance) { change in
                if save(change) { draft = nil }
            }
        }
    }

    private var floors: [String] { roomsByFloor.keys.sorted() }
}

private struct LayoutDraft: Identifiable {
    let id = UUID()
    let isRoom: Bool
    var name = ""
    var floor = ""
    var previousFloor: String?
    var previousRoom: String?

    var kind: String { isRoom ? "room" : "floor" }
}

private struct LayoutEditor: View {
    @State var draft: LayoutDraft
    var roomsByFloor: [String: [String]]
    var toggleAppearance: () -> Void
    var save: (LayoutChange) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var confirmDelete = false

    var body: some View {
        NavigationStack {
            BoopScreen(
                title: "\(draft.previousFloor == nil ? "Add" : "Edit") \(draft.kind)",
                toggleAppearance: toggleAppearance
            ) {
                BoopEditorActions(cancel: { dismiss() }, canSave: !cleanedName.isEmpty && !isDuplicate) {
                    if draft.isRoom {
                        save(.saveRoom(previousFloor: draft.previousFloor, previousRoom: draft.previousRoom,
                                       floor: draft.floor, name: cleanedName))
                    } else {
                        save(.saveFloor(previous: draft.previousFloor, name: cleanedName))
                    }
                }
            } content: {
                Form {
                    TextField(draft.isRoom ? "Room name" : "Floor name", text: $draft.name)
                    if draft.isRoom {
                        Picker("Floor", selection: $draft.floor) {
                            ForEach(roomsByFloor.keys.sorted(), id: \.self) { Text($0).tag($0) }
                        }
                    }
                    if draft.previousFloor != nil {
                        Button("Delete \(draft.kind)", role: .destructive) { confirmDelete = true }
                    }
                }
            }
            .confirmationDialog("Delete this \(draft.kind)?", isPresented: $confirmDelete, titleVisibility: .visible) {
                if let floor = draft.previousFloor {
                    Button("Delete \(draft.kind)", role: .destructive) {
                        if let room = draft.previousRoom {
                            save(.deleteRoom(floor: floor, name: room))
                        } else {
                            save(.deleteFloor(floor))
                        }
                    }
                }
            } message: {
                Text(draft.isRoom
                     ? "Devices in this room will become unassigned."
                     : "Rooms on this floor will be removed. Their devices will become unassigned.")
            }
        }
    }

    private var cleanedName: String {
        draft.name.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var isDuplicate: Bool {
        if draft.isRoom {
            return (roomsByFloor[draft.floor] ?? []).contains {
                (draft.floor != draft.previousFloor || $0 != draft.previousRoom)
                    && $0.localizedCaseInsensitiveCompare(cleanedName) == .orderedSame
            }
        }
        return roomsByFloor.keys.contains {
            $0 != draft.previousFloor && $0.localizedCaseInsensitiveCompare(cleanedName) == .orderedSame
        }
    }
}
