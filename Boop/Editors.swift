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
                BoopEditorActions(cancel: { dismiss() }, canSave: !cleaned(device.name).isEmpty && (device.floor.isEmpty || !device.room.isEmpty)) {
                    var updated = device
                    updated.name = cleaned(updated.name)
                    updated.floor = cleaned(updated.floor)
                    updated.room = cleaned(updated.room)
                    onSave(updated)
                }
            } content: {
                Form {
                    Section("Device") {
                        TextField("Name", text: $device.name)
                        Picker("Type", selection: $device.kind) {
                            ForEach(DeviceKind.allCases) { kind in
                                Label(kind.rawValue, systemImage: kind.icon).tag(kind)
                            }
                        }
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
                        Section("Location") {
                            Picker("Floor", selection: $device.floor) {
                                Text("Unassigned").tag("")
                                ForEach(roomsByFloor.keys.filter { !$0.isEmpty }.sorted(), id: \.self) { Text($0).tag($0) }
                            }
                            .onChange(of: device.floor) {
                                if !(roomsByFloor[device.floor] ?? []).contains(device.room) {
                                    device.room = ""
                                }
                            }
                            if !device.floor.isEmpty || !(roomsByFloor[""] ?? []).isEmpty {
                                Picker("Room", selection: $device.room) {
                                    Text(device.floor.isEmpty ? "Unassigned" : "Choose a room").tag("")
                                    ForEach((roomsByFloor[device.floor] ?? []).sorted(), id: \.self) { Text($0).tag($0) }
                                }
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
