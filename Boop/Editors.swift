import SwiftUI

struct DeviceEditor: View {
    @State var device: HomeDevice
    var roomsByFloor: [String: [String]]? = nil
    var onDelete: (() -> Void)? = nil
    @State private var confirmDelete = false
    var toggleAppearance: () -> Void
    var onSave: (HomeDevice) -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            BoopScreen(title: "Device", toggleAppearance: toggleAppearance) {
                BoopEditorActions(cancel: { dismiss() }, canSave: !cleaned(device.name).isEmpty) {
                    var updated = device
                    updated.name = cleaned(updated.name)
                    if updated.isPairedLight { updated.kind = .light }
                    updated.room = cleaned(updated.room)
                    updated.floor = updated.room.isEmpty ? "" : cleaned(updated.floor)
                    onSave(updated)
                }
            } content: {
                Form {
                    Section("Device") {
                        TextField("Name", text: $device.name)
                        if device.isPairedLight {
                            LabeledContent("Type", value: DeviceKind.light.rawValue)
                        } else {
                            Picker("Type", selection: $device.kind) {
                                ForEach(DeviceKind.allCases) { kind in
                                    Label(kind.rawValue, systemImage: kind.icon).tag(kind)
                                }
                            }
                        }
                    }
                    if let light = device.matterLight {
                        MatterLightControls(light: light)
                    }
                    if let address = device.lastDiscoveredAddress {
                        Section {
                            LabeledContent("Last seen address", value: address)
                            if let name = device.discoveryName {
                                LabeledContent("Advertised name", value: name)
                            }
                            if let suffix = device.discoveryIDSuffix {
                                LabeledContent("Device ID ending", value: suffix)
                            }
                            if let product = device.discoveryProduct {
                                LabeledContent("Product ID", value: product)
                            }
                            if let version = device.discoveryVersion {
                                LabeledContent("LAN version", value: version)
                            }
                        } header: {
                            Text("Discovery")
                        } footer: {
                            Text("Blinking is available once Boop can control the light.")
                        }
                    }
                    if let roomsByFloor {
                        Section {
                            RoomPicker(roomsByFloor: roomsByFloor, selection: roomSelection)
                        } header: {
                            Text("Location")
                        } footer: {
                            if roomsByFloor.values.allSatisfy(\.isEmpty) {
                                Text("Add a room in Layout to assign this device.")
                            }
                        }
                    }
                    if onDelete != nil {
                        Button("Delete device", role: .destructive) { confirmDelete = true }
                    }
                }
                .confirmationDialog("Delete \(device.name)?", isPresented: $confirmDelete, titleVisibility: .visible) {
                    Button("Delete device", role: .destructive) { onDelete?() }
                } message: {
                    Text("This removes it from Boop and from saved moods.")
                }
            }
        }
    }

    private var roomSelection: Binding<RoomLocation?> {
        $device.roomLocation
    }
}

struct RoomPicker: View {
    let roomsByFloor: [String: [String]]
    @Binding var selection: RoomLocation?

    var body: some View {
        let rooms = sortedRoomLocations(roomsByFloor)
        Picker("Room", selection: $selection) {
            Text("Unassigned").tag(nil as RoomLocation?)
            ForEach(rooms) { room in
                let repeated = rooms.contains {
                    $0.name.localizedCaseInsensitiveCompare(room.name) == .orderedSame && $0.floor != room.floor
                }
                Text(repeated ? "\(room.name) · \(room.floor.isEmpty ? "No floor" : room.floor)" : room.name)
                    .tag(Optional(room))
            }
        }
    }
}

struct LightRoomSection: View {
    let roomsByFloor: [String: [String]]
    let room: RoomLocation?
    let assign: (RoomLocation?) -> Void
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        Section("Location") {
            RoomPicker(roomsByFloor: roomsByFloor, selection: Binding(get: { room }, set: assign))
            if roomsByFloor.values.allSatisfy(\.isEmpty) {
                Text("Add a room in Layout to assign this light.").foregroundStyle(.secondary)
            }
        }
        .listRowBackground(BoopPalette.surface(scheme))
    }
}

struct MoodEditor: View {
    @State var mood: HomeMood
    var lights: [HomeDevice]
    var toggleAppearance: () -> Void
    var onSave: (HomeMood) -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            BoopScreen(title: "Mood", toggleAppearance: toggleAppearance) {
                BoopEditorActions(cancel: { dismiss() }, canSave: !cleaned(mood.name).isEmpty && !mood.brightness.isEmpty) {
                    var updated = mood
                    updated.name = cleaned(updated.name)
                    onSave(updated)
                }
            } content: {
                Form {
                    TextField("Mood name", text: $mood.name)
                    Section("Lights") {
                        ForEach(lights) { light in
                            Toggle(isOn: Binding(
                                get: { mood.brightness[light.id] != nil },
                                set: { mood.brightness[light.id] = $0 ? 50 : nil }
                            )) {
                                VStack(alignment: .leading) {
                                    Text(light.name)
                                    Text(light.room.isEmpty ? "Unassigned" : light.floor.isEmpty ? light.room : "\(light.floor) · \(light.room)")
                                        .font(.subheadline)
                                        .foregroundStyle(.secondary)
                                }
                            }
                            if let brightness = mood.brightness[light.id] {
                                Slider(value: Binding(
                                    get: { mood.brightness[light.id] ?? brightness },
                                    set: { mood.brightness[light.id] = $0 }
                                ), in: 0...100, step: 1) {
                                    Text("\(light.name) brightness")
                                }
                                .accessibilityValue("\(Int(brightness)) percent")
                                Text(brightness == 0 ? "Off" : "\(Int(brightness))% brightness")
                                    .font(.subheadline)
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                }
            }
        }
    }
}

private func cleaned(_ text: String) -> String {
    text.trimmingCharacters(in: .whitespacesAndNewlines)
}
