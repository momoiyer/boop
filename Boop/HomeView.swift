import SwiftUI

struct HomeView: View {
    var isDark: Bool
    var toggleAppearance: () -> Void
    @AppStorage("homeInventory") private var savedInventory = Data()
    @State private var inventory = HomeInventory()
    @State private var editor: Editor?
    @State private var storageError = false
    @State private var loaded = false
    @Environment(\.colorScheme) private var colorScheme

    private enum Editor: Identifiable {
        case device(HomeDevice)
        case mood(HomeMood)

        var id: UUID {
            switch self {
            case .device(let device): device.id
            case .mood(let mood): mood.id
            }
        }
    }

    var body: some View {
        TabView {
            devicesTab
                .tabItem { Label("Devices", systemImage: "lightbulb") }
            NavigationStack {
                BoopScreen(title: "Layout", toggleAppearance: toggleAppearance) {
                    LayoutView(roomsByFloor: inventory.roomsByFloor, toggleAppearance: toggleAppearance) { change in
                        var next = inventory
                        next.apply(change)
                        return save(next)
                    }
                }
            }
            .tabItem { Label("Layout", systemImage: "square.grid.2x2") }
            NavigationStack {
                BoopScreen(title: "Settings", toggleAppearance: toggleAppearance) {
                    List {
                        Section("Appearance") {
                            Toggle("Dark mode", isOn: Binding(
                                get: { isDark },
                                set: { if $0 != isDark { toggleAppearance() } }
                            ))
                        }
                        .listRowBackground(BoopPalette.surface(colorScheme))
                        Section("Moods") {
                            ForEach(inventory.moods) { mood in
                                Button(mood.name, systemImage: "moon.stars") { editor = .mood(mood) }
                            }
                            Button("Create mood", systemImage: "plus") { editor = .mood(HomeMood()) }
                                .disabled(!inventory.devices.contains { $0.kind == .light })
                        }
                        .listRowBackground(BoopPalette.surface(colorScheme))
                    }
                    .listStyle(.insetGrouped)
                }
            }
            .tabItem { Label("Settings", systemImage: "gearshape") }
        }
        .disabled(!loaded)
        .task {
            if !savedInventory.isEmpty {
                do {
                    inventory = try JSONDecoder().decode(HomeInventory.self, from: savedInventory)
                } catch {
                    storageError = true
                    return
                }
            }
            loaded = true
        }
        .sheet(item: $editor) { editor in
            switch editor {
            case .device(let device):
                let existing = inventory.devices.contains { $0.id == device.id }
                DeviceEditor(
                    device: device,
                    roomsByFloor: existing ? inventory.roomsByFloor : nil,
                    onDelete: existing ? { deleteDevice(device) } : nil,
                    toggleAppearance: toggleAppearance
                ) { updated in
                    var next = inventory
                    next.devices.removeAll { $0.id == updated.id }
                    next.devices.append(updated)
                    if updated.kind != .light {
                        for index in next.moods.indices {
                            next.moods[index].brightness.removeValue(forKey: updated.id)
                        }
                    }
                    save(next)
                }
            case .mood(let mood):
                MoodEditor(mood: mood, lights: inventory.devices.filter { $0.kind == .light }, toggleAppearance: toggleAppearance) { updated in
                    var next = inventory
                    next.moods.removeAll { $0.id == updated.id }
                    next.moods.append(updated)
                    save(next)
                }
            }
        }
        .alert("Home data couldn’t be loaded or saved", isPresented: $storageError) {
            Button("OK", role: .cancel) {}
        }
    }

    private var devicesTab: some View {
        NavigationStack {
            BoopScreen(title: "Devices", toggleAppearance: toggleAppearance) {
                Button("Add device", systemImage: "plus") {
                    editor = .device(HomeDevice())
                }
                .labelStyle(.iconOnly)
                .frame(minWidth: 44, minHeight: 44)
                .accessibilityIdentifier("addDevice")
            } content: {
                List {
                    Section {
                        NavigationLink {
                            FindDevicesView(devices: inventory.devices, toggleAppearance: toggleAppearance) { device in
                                if let identity = device.discoveryIdentity,
                                   inventory.devices.contains(where: { $0.discoveryIdentity == identity }) {
                                    return true
                                }
                                var next = inventory
                                next.devices.append(device)
                                return save(next)
                            }
                        } label: {
                            Label("Find Devices", systemImage: "wifi")
                        }
                    }
                    .listRowBackground(BoopPalette.surface(colorScheme))

                    if inventory.devices.isEmpty {
                        Section {
                            Button("Add your first device", systemImage: "lightbulb") {
                                editor = .device(HomeDevice())
                            }
                        } footer: {
                            Text("Give it a name and choose its type. You can assign a room later.")
                        }
                        .listRowBackground(BoopPalette.surface(colorScheme))
                    } else {
                        rooms
                    }
                }
                .listStyle(.insetGrouped)
            }
        }
    }

    private var rooms: some View {
        ForEach(grouped(inventory.devices, by: \.floor), id: \.key) { floor in
            ForEach(grouped(floor.value, by: \.room), id: \.key) { room in
                Section {
                    ForEach(room.value.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }) { device in
                        Button {
                            editor = .device(device)
                        } label: {
                            Label {
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(device.name).foregroundStyle(.primary)
                                    Text(device.kind.rawValue).font(.subheadline).foregroundStyle(.secondary)
                                }
                            } icon: {
                                Image(systemName: device.kind.icon).foregroundStyle(.tint)
                            }
                        }
                        .buttonStyle(.plain)
                    }
                } header: {
                    Text(floor.key.isEmpty ? (room.key.isEmpty ? "Unassigned" : room.key) : "\(floor.key) · \(room.key)")
                }
                .listRowBackground(BoopPalette.surface(colorScheme))
            }
        }
    }

    private func deleteDevice(_ device: HomeDevice) {
        var next = inventory
        next.devices.removeAll { $0.id == device.id }
        for index in next.moods.indices {
            next.moods[index].brightness.removeValue(forKey: device.id)
        }
        save(next)
    }

    private func grouped(_ devices: [HomeDevice], by keyPath: KeyPath<HomeDevice, String>) -> [(key: String, value: [HomeDevice])] {
        Dictionary(grouping: devices) { $0[keyPath: keyPath] }.sorted {
            $0.key.localizedStandardCompare($1.key) == .orderedAscending
        }
    }

    @discardableResult
    private func save(_ updated: HomeInventory) -> Bool {
        do {
            savedInventory = try JSONEncoder().encode(updated)
            inventory = updated
            editor = nil
            return true
        } catch {
            storageError = true
            return false
        }
    }
}
