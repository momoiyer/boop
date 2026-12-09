import SwiftUI

struct LayoutView: View {
    var roomsByFloor: [String: [String]]
    var lights: [HomeDevice]
    var toggleAppearance: () -> Void
    var save: (LayoutChange) -> Bool

    @State private var draft: LayoutDraft?
    @State private var floorToDelete: String?
    @State private var confirmFloorDeletion = false
    @State private var roomToDelete: RoomLocation?
    @State private var confirmRoomDeletion = false
    @State private var section = LayoutSection.floors
    @Environment(\.colorScheme) private var scheme

    private enum LayoutSection: String, CaseIterable, Identifiable {
        case floors = "Floors"
        case rooms = "Rooms"
        var id: Self { self }
    }

    var body: some View {
        VStack(spacing: 8) {
            Picker("Layout section", selection: $section) {
                ForEach(LayoutSection.allCases) { Text($0.rawValue).tag($0) }
            }
            .pickerStyle(.segmented)
            .padding(.horizontal, 24)

            List {
                if section == .floors {
                    floorList
                } else {
                    roomList
                }
            }
            .listStyle(.insetGrouped)
        }
        .alert("Delete floor?", isPresented: $confirmFloorDeletion, presenting: floorToDelete) { floor in
            Button("Cancel", role: .cancel) { floorToDelete = nil }
            Button("Delete floor", role: .destructive) {
                if save(.deleteFloor(floor)) { floorToDelete = nil }
            }
        } message: { floor in
            Text("Rooms on \(floor) will move to Unassigned. Devices will stay in their rooms.")
        }
        .alert("Delete room?", isPresented: $confirmRoomDeletion, presenting: roomToDelete) { room in
            Button("Cancel", role: .cancel) { roomToDelete = nil }
            Button("Delete room", role: .destructive) {
                if save(.deleteRoom(floor: room.floor, name: room.name)) { roomToDelete = nil }
            }
        } message: { room in
            Text("Devices in \(room.name) will become unassigned.")
        }
        .sheet(item: $draft) { current in
            LayoutEditor(draft: current, roomsByFloor: roomsByFloor, lights: lights, toggleAppearance: toggleAppearance) { change in
                if save(change) { draft = nil }
            }
        }
    }

    private var floorList: some View {
        Group {
            Section {
                Button("Add floor", systemImage: "plus") { draft = LayoutDraft(isRoom: false) }
            }
            .listRowBackground(BoopPalette.surface(scheme))
            Section {
                if floors.isEmpty {
                    Text("Add a floor to group your rooms.").foregroundStyle(.secondary)
                }
                ForEach(floors, id: \.self) { floor in
                    HStack(spacing: 4) {
                        Button {
                            draft = LayoutDraft(isRoom: false, name: floor, previousFloor: floor)
                        } label: {
                            Label(floor, systemImage: "square.stack")
                                .font(.headline)
                                .foregroundStyle(.primary)
                                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                                .contentShape(Rectangle())
                        }
                        .accessibilityHint("Opens floor settings")

                        let count = roomsByFloor[floor]?.count ?? 0
                        countIndicator(count, icon: "door.left.hand.open", label: "Rooms on \(floor): \(count)")

                        Button(role: .destructive) {
                            floorToDelete = floor
                            confirmFloorDeletion = true
                        } label: {
                            Image(systemName: "trash").frame(width: 44, height: 44)
                                .contentShape(Rectangle())
                        }
                        .accessibilityLabel("Delete \(floor)")
                    }
                    .buttonStyle(.borderless)
                }
            }
            .listRowBackground(BoopPalette.surface(scheme))
        }
    }

    private var roomList: some View {
        Group {
            Section {
                Button("Add room", systemImage: "plus") { draft = LayoutDraft(isRoom: true) }
            }
            .listRowBackground(BoopPalette.surface(scheme))

            Section {
                if rooms.isEmpty {
                    Text("No rooms yet.").foregroundStyle(.secondary)
                }
                ForEach(rooms) { room in
                    let assignedLights = lights.filter { $0.roomLocation == room }
                    HStack(spacing: 4) {
                        Button {
                            draft = LayoutDraft(
                                isRoom: true, name: room.name, floor: room.floor,
                                previousFloor: room.floor, previousRoom: room.name,
                                lightIDs: Set(assignedLights.map(\.id))
                            )
                        } label: {
                            Label {
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(room.name).foregroundStyle(.primary)
                                    Text(room.floor.isEmpty ? "Unassigned" : room.floor)
                                        .font(.subheadline)
                                        .foregroundStyle(.secondary)
                                }
                            } icon: {
                                Image(systemName: "door.left.hand.open")
                            }
                            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                            .contentShape(Rectangle())
                        }
                        .accessibilityLabel(room.name)
                        .accessibilityValue(room.floor.isEmpty ? "Unassigned" : room.floor)

                        countIndicator(assignedLights.count, icon: "lightbulb",
                                       label: "Lights in \(room.name): \(assignedLights.count)")

                        Button(role: .destructive) {
                            roomToDelete = room
                            confirmRoomDeletion = true
                        } label: {
                            Image(systemName: "trash")
                                .frame(width: 44, height: 44)
                                .contentShape(Rectangle())
                        }
                        .accessibilityLabel("Delete \(room.name)")
                        .accessibilityHint(room.floor.isEmpty ? "Unassigned floor" : room.floor)
                    }
                    .buttonStyle(.borderless)
                }
            }
            .listRowBackground(BoopPalette.surface(scheme))
        }
    }

    @ViewBuilder
    private func countIndicator(_ count: Int, icon: String, label: String) -> some View {
        if count > 0 {
            HStack(spacing: 3) {
                ForEach(0..<min(count, 3), id: \.self) { _ in
                    Image(systemName: icon)
                }
                if count > 3 {
                    Text("+\(count - 3)").monospacedDigit()
                }
            }
            .font(.subheadline)
            .foregroundStyle(.secondary)
            .fixedSize()
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(label)
        }
    }

    private var floors: [String] { roomsByFloor.keys.filter { !$0.isEmpty }.sorted() }
    private var rooms: [RoomLocation] { sortedRoomLocations(roomsByFloor) }
}

private struct LayoutDraft: Identifiable {
    let id = UUID()
    let isRoom: Bool
    var name = ""
    var floor = ""
    var previousFloor: String?
    var previousRoom: String?
    var lightIDs: Set<UUID> = []

    var kind: String { isRoom ? "room" : "floor" }
}

private struct LayoutEditor: View {
    @State var draft: LayoutDraft
    var roomsByFloor: [String: [String]]
    var lights: [HomeDevice]
    var toggleAppearance: () -> Void
    var save: (LayoutChange) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var assignedRooms: Set<RoomLocation> = []
    @State private var removedRooms: Set<String> = []

    var body: some View {
        NavigationStack {
            BoopScreen(
                title: "\(draft.previousFloor == nil ? "Add" : "Edit") \(draft.kind)",
                toggleAppearance: toggleAppearance
            ) {
                BoopEditorActions(cancel: { dismiss() }, canSave: !cleanedName.isEmpty && !isDuplicate) {
                    if draft.isRoom {
                        save(.saveRoom(previousFloor: draft.previousFloor, previousRoom: draft.previousRoom,
                                       floor: draft.floor, name: cleanedName, lightIDs: draft.lightIDs))
                    } else {
                        save(.saveFloor(
                            previous: draft.previousFloor,
                            name: cleanedName,
                            assigning: availableRooms.filter { assignedRooms.contains($0) },
                            removing: removedRooms.sorted()
                        ))
                    }
                }
            } content: {
                Form {
                    TextField(draft.isRoom ? "Room name" : "Floor name", text: $draft.name)
                    if draft.isRoom {
                        Picker("Floor", selection: $draft.floor) {
                            Text("Unassigned").tag("")
                            ForEach(roomsByFloor.keys.filter { !$0.isEmpty }.sorted(), id: \.self) {
                                Text($0).tag($0)
                            }
                        }
                        Section("Lights") {
                            if lights.isEmpty {
                                Text("Pair a light to assign it here.").foregroundStyle(.secondary)
                            }
                            ForEach(lights) { light in
                                Toggle(isOn: Binding(
                                    get: { draft.lightIDs.contains(light.id) },
                                    set: { selected in
                                        if selected { draft.lightIDs.insert(light.id) }
                                        else { draft.lightIDs.remove(light.id) }
                                    }
                                )) {
                                    VStack(alignment: .leading, spacing: 3) {
                                        Text(light.name)
                                        if let room = light.roomLocation,
                                           room != RoomLocation(floor: draft.previousFloor ?? "", name: draft.previousRoom ?? "") {
                                            Text("Move from \(room.name)").font(.subheadline).foregroundStyle(.secondary)
                                        }
                                    }
                                }
                            }
                        }
                    } else if let floor = draft.previousFloor {
                        floorAssignments(floor)
                    }
                }
            }

        }
    }

    @ViewBuilder
    private func floorAssignments(_ floor: String) -> some View {
        let currentRooms = (roomsByFloor[floor] ?? []).sorted().filter { !removedRooms.contains($0) }
        Section("Rooms on this floor") {
            if currentRooms.isEmpty && assignedRooms.isEmpty {
                Text("No rooms assigned.").foregroundStyle(.secondary)
            }
            ForEach(currentRooms, id: \.self) { room in
                HStack {
                    Text(room)
                    Spacer()
                    Button("Remove \(room) from this floor", systemImage: "minus.circle") {
                        removedRooms.insert(room)
                    }
                    .labelStyle(.iconOnly)
                    .buttonStyle(.borderless)
                }
            }
            ForEach(availableRooms.filter { assignedRooms.contains($0) }) { room in
                HStack {
                    Text(room.name)
                    Spacer()
                    Button("Remove \(room.name) from this floor", systemImage: "minus.circle") {
                        assignedRooms.remove(room)
                    }
                    .labelStyle(.iconOnly)
                    .buttonStyle(.borderless)
                }
            }
        }

        let choices = availableRooms.filter { !assignedRooms.contains($0) }
        if !choices.isEmpty || !removedRooms.isEmpty {
            Section("Assign rooms to this floor") {
                ForEach(removedRooms.sorted(), id: \.self) { room in
                    Button("Keep \(room)", systemImage: "arrow.uturn.backward") { removedRooms.remove(room) }
                }
                ForEach(choices) { room in
                    Button {
                        assignedRooms.insert(room)
                    } label: {
                        Label {
                            VStack(alignment: .leading) {
                                Text(room.name)
                                Text(room.floor.isEmpty ? "Unassigned" : "Move from \(room.floor)")
                                    .font(.subheadline)
                                    .foregroundStyle(.secondary)
                            }
                        } icon: {
                            Image(systemName: "plus.circle")
                        }
                    }
                    .accessibilityLabel("Assign \(room.name)")
                    .accessibilityHint(room.floor.isEmpty ? "Unassigned" : "Move from \(room.floor)")
                }
            }
        }
    }

    private var availableRooms: [RoomLocation] {
        sortedRoomLocations(roomsByFloor).filter { $0.floor != draft.previousFloor }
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


func sortedRoomLocations(_ roomsByFloor: [String: [String]]) -> [RoomLocation] {
    roomsByFloor.flatMap { floor, rooms in rooms.map { RoomLocation(floor: floor, name: $0) } }
        .sorted { first, second in
            let comparison = first.name.localizedStandardCompare(second.name)
            return comparison == .orderedSame ? first.floor < second.floor : comparison == .orderedAscending
        }
}
