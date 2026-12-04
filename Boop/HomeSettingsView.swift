import SwiftUI

struct HomeSettingsView: View {
    @State var roomsByFloor: [String: [String]]
    var saveLayout: ([String: [String]]) -> Bool

    @AppStorage("appearance") private var appearance = "Light"
    @State private var floor = ""
    @State private var room = ""
    @State private var selectedFloor = ""

    var body: some View {
        Form {
            Section("Appearance") {
                Picker("Appearance", selection: $appearance) {
                    Text("Light").tag("Light")
                    Text("Dark").tag("Dark")
                    Text("System").tag("System")
                }
                .pickerStyle(.segmented)
            }
            Section("Floors") {
                ForEach(roomsByFloor.keys.sorted(), id: \.self) { Text($0) }
                TextField("Floor name", text: $floor)
                Button("Add floor") {
                    var updated = roomsByFloor
                    updated[clean(floor)] = []
                    if saveLayout(updated) {
                        roomsByFloor = updated
                        selectedFloor = clean(floor)
                        floor = ""
                    }
                }
                .disabled(clean(floor).isEmpty || contains(Array(roomsByFloor.keys), clean(floor)))
            }
            Section("Rooms") {
                if roomsByFloor.isEmpty {
                    Text("Add a floor before creating a room.").foregroundStyle(.secondary)
                } else {
                    Picker("Floor", selection: $selectedFloor) {
                        Text("Select a floor").tag("")
                        ForEach(roomsByFloor.keys.sorted(), id: \.self) { Text($0).tag($0) }
                    }
                    ForEach((roomsByFloor[selectedFloor] ?? []).sorted(), id: \.self) { Text($0) }
                    TextField("Room name", text: $room)
                    Button("Add room") {
                        var updated = roomsByFloor
                        updated[selectedFloor, default: []].append(clean(room))
                        if saveLayout(updated) {
                            roomsByFloor = updated
                            room = ""
                        }
                    }
                    .disabled(selectedFloor.isEmpty || clean(room).isEmpty
                              || contains(roomsByFloor[selectedFloor] ?? [], clean(room)))
                }
            }
        }
        .navigationTitle("Home Settings")
    }

    private func clean(_ name: String) -> String {
        name.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func contains(_ names: [String], _ name: String) -> Bool {
        names.contains { $0.localizedCaseInsensitiveCompare(name) == .orderedSame }
    }
}
