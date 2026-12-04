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

    private var paper: Color {
        colorScheme == .dark
            ? Color(red: 0.14, green: 0.12, blue: 0.11)
            : Color(red: 0.98, green: 0.95, blue: 0.90)
    }

    private var card: Color {
        colorScheme == .dark
            ? Color(red: 0.22, green: 0.18, blue: 0.16)
            : Color(red: 1, green: 0.985, blue: 0.96)
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 32) {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Home")
                            .font(.system(.largeTitle, design: .serif, weight: .semibold))
                            .accessibilityAddTraits(.isHeader)
                        Text("Your rooms, devices, and moods.")
                            .foregroundStyle(.secondary)
                    }

                    NavigationLink {
                        FindDevicesView(devices: inventory.devices) { device in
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
                            .font(.headline)
                    }
                    .buttonStyle(.borderedProminent)

                    NavigationLink {
                        HomeSettingsView(roomsByFloor: inventory.roomsByFloor, saveLayout: { layout in
                            var next = inventory
                            next.layout = layout
                            return save(next)
                        })
                    } label: {
                        Label("Home Settings", systemImage: "gearshape")
                    }

                    if inventory.devices.isEmpty {
                        VStack(alignment: .leading, spacing: 14) {
                            Image(systemName: "lightbulb")
                                .font(.title2)
                                .foregroundStyle(.tint)
                            Text("Add your first device")
                                .font(.system(.title2, design: .serif))
                            Text("Give it a name and choose its type. You can assign a room later.")
                                .foregroundStyle(.secondary)
                            Button("Add device") { editor = .device(HomeDevice()) }
                                .buttonStyle(.borderedProminent)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(24)
                        .background(card, in: RoundedRectangle(cornerRadius: 24))
                    } else {
                        rooms
                        moods
                    }
                }
                .frame(maxWidth: 620)
                .padding(24)
                .frame(maxWidth: .infinity)
            }
            .background(paper.ignoresSafeArea())
            .toolbar {
                ToolbarItemGroup(placement: .primaryAction) {
                    Button(
                        isDark ? "Switch to Light mode" : "Switch to Dark mode",
                        systemImage: isDark ? "sun.max" : "moon",
                        action: toggleAppearance
                    )
                    .labelStyle(.iconOnly)
                    .accessibilityIdentifier("appearanceToggle")

                    Button("Add device", systemImage: "plus") {
                        editor = .device(HomeDevice())
                    }
                    .labelStyle(.iconOnly)
                }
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
                    DeviceEditor(
                        device: device,
                        roomsByFloor: inventory.devices.contains { $0.id == device.id } ? inventory.roomsByFloor : nil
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
                    MoodEditor(mood: mood, lights: inventory.devices.filter { $0.kind == .light }) { updated in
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
    }

    private var rooms: some View {
        ForEach(grouped(inventory.devices, by: \.floor), id: \.key) { floor in
            VStack(alignment: .leading, spacing: 14) {
                Text(floor.key.isEmpty ? "Unassigned" : floor.key)
                    .font(.system(.title2, design: .serif, weight: .semibold))
                    .accessibilityAddTraits(.isHeader)
                ForEach(grouped(floor.value, by: \.room), id: \.key) { room in
                    VStack(alignment: .leading, spacing: 8) {
                        if !room.key.isEmpty {
                            Text(room.key).font(.headline)
                        }
                        ForEach(room.value.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }) { device in
                            Button {
                                editor = .device(device)
                            } label: {
                                HStack(spacing: 14) {
                                    Image(systemName: device.kind.icon)
                                        .foregroundStyle(.tint)
                                        .frame(width: 28)
                                    VStack(alignment: .leading, spacing: 3) {
                                        Text(device.name).foregroundStyle(.primary)
                                        Text("\(device.kind.rawValue) · Inventory only")
                                            .font(.subheadline)
                                            .foregroundStyle(.secondary)
                                    }
                                    Spacer()
                                    Image(systemName: "chevron.right")
                                        .font(.caption.weight(.semibold))
                                        .foregroundStyle(.secondary)
                                }
                                .padding(.vertical, 10)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(18)
                    .background(card, in: RoundedRectangle(cornerRadius: 22))
                }
            }
        }
    }

    private var moods: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Moods")
                .font(.system(.title2, design: .serif, weight: .semibold))
                .accessibilityAddTraits(.isHeader)
            if !inventory.moods.isEmpty {
                Text("Saved settings for when lights are connected.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            ForEach(inventory.moods) { mood in
                Button(mood.name, systemImage: "moon.stars") {
                    editor = .mood(mood)
                }
                .buttonStyle(.bordered)
            }
            if inventory.devices.contains(where: { $0.kind == .light }) {
                Button("Create mood", systemImage: "plus") {
                    editor = .mood(HomeMood())
                }
                .buttonStyle(.bordered)
            }
        }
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
