import SwiftUI

struct DeviceEditor: View {
    @State var device: HomeDevice
    var onSave: (HomeDevice) -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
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
                    Section("Discovery") {
                        LabeledContent("Last seen address", value: address)
                    }
                }
                Section("Location") {
                    TextField("Floor", text: $device.floor)
                    TextField("Room", text: $device.room)
                }
            }
            .navigationTitle("Device details")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        var updated = device
                        updated.name = cleaned(updated.name)
                        updated.floor = cleaned(updated.floor)
                        updated.room = cleaned(updated.room)
                        onSave(updated)
                    }
                    .disabled([device.name, device.floor, device.room].contains { cleaned($0).isEmpty })
                }
            }
        }
    }
}

struct MoodEditor: View {
    @State var mood: HomeMood
    var lights: [HomeDevice]
    var onSave: (HomeMood) -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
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
                                Text("\(light.floor) · \(light.room)")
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
            .navigationTitle("Mood settings")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        var updated = mood
                        updated.name = cleaned(updated.name)
                        onSave(updated)
                    }
                    .disabled(cleaned(mood.name).isEmpty || mood.brightness.isEmpty)
                }
            }
        }
    }
}

private func cleaned(_ text: String) -> String {
    text.trimmingCharacters(in: .whitespacesAndNewlines)
}
