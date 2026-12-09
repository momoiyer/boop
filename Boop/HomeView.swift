import SwiftUI

struct HomeView: View {
    var isDark: Bool
    var toggleAppearance: () -> Void
    @AppStorage("homeInventory") private var savedInventory = Data()
    @State private var inventory = HomeInventory()
    @State private var editor: Editor?
    @State private var setup: DeviceSetup?
    @State private var storageError = false
    @State private var loaded = false
    @Environment(\.colorScheme) private var colorScheme

    private enum DeviceSetup {
        case bluetooth, matter, scan
    }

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
                    LayoutView(roomsByFloor: inventory.roomsByFloor, lights: pairedLights, toggleAppearance: toggleAppearance) { change in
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

    private var pairedLights: [HomeDevice] {
        inventory.devices.filter(\.isPairedLight).sorted {
            $0.name.localizedStandardCompare($1.name) == .orderedAscending
        }
    }

    private var devicesTab: some View {
        NavigationStack {
            BoopScreen(title: "Devices", toggleAppearance: toggleAppearance) {
                Menu {
                    #if canImport(ThingSmartHomeKit)
                    Button("Pair via Bluetooth", systemImage: "dot.radiowaves.left.and.right") { setup = .bluetooth }
                    #endif
                    Button("Add Matter light", systemImage: "lightbulb.led") { setup = .matter }
                    Button("Scan devices", systemImage: "wifi") { setup = .scan }
                } label: {
                    Image(systemName: "plus")
                        .frame(minWidth: 44, minHeight: 44)
                }
                .accessibilityLabel("Add device")
                .accessibilityIdentifier("addDevice")
            } content: {
                List {
                    Section("Lights") {
                        if pairedLights.isEmpty {
                            Text("No paired lights yet. Tap + to add a light.")
                                .foregroundStyle(.secondary)
                        }
                        ForEach(pairedLights) { device in
                            NavigationLink(value: device.id) {
                                Label {
                                    VStack(alignment: .leading, spacing: 3) {
                                        Text(device.name).foregroundStyle(.primary)
                                        if !device.room.isEmpty {
                                            Text(device.room).font(.subheadline).foregroundStyle(.secondary)
                                        }
                                    }
                                } icon: {
                                    Image(systemName: "lightbulb").foregroundStyle(.tint)
                                }
                            }
                        }
                    }
                    .listRowBackground(BoopPalette.surface(colorScheme))
                }
                .listStyle(.insetGrouped)
            }
            .navigationDestination(item: $setup, destination: setupDestination)
            .navigationDestination(for: UUID.self) { id in
                if let device = inventory.devices.first(where: { $0.id == id }) {
                    lightDestination(device)
                } else {
                    ContentUnavailableView("Light removed", systemImage: "lightbulb.slash")
                        .navigationBarBackButtonHidden(false)
                }
            }
        }
    }

    @ViewBuilder
    private func setupDestination(_ setup: DeviceSetup) -> some View {
        switch setup {
        case .bluetooth:
            #if canImport(ThingSmartHomeKit)
            TuyaLightView(device: nil, toggleAppearance: toggleAppearance, savePairing: saveTuyaLight)
            #else
            EmptyView()
            #endif
        case .matter:
            MatterSetupView(toggleAppearance: toggleAppearance) { name, address in
                if inventory.devices.contains(where: { $0.matterLight?.nodeID == address.nodeID }) {
                    return true
                }
                var next = inventory
                next.devices.append(HomeDevice(name: name, matterLight: address))
                return save(next)
            }
        case .scan:
            FindDevicesView(devices: inventory.devices, toggleAppearance: toggleAppearance) { device in
                if let identity = device.discoveryIdentity,
                   inventory.devices.contains(where: { $0.discoveryIdentity == identity }) {
                    return true
                }
                var next = inventory
                next.devices.append(device)
                return save(next)
            }
        }
    }

    @ViewBuilder
    private func lightDestination(_ device: HomeDevice) -> some View {
        #if canImport(ThingSmartHomeKit)
        if device.tuyaDeviceID != nil {
            TuyaLightView(device: device, toggleAppearance: toggleAppearance, savePairing: saveTuyaLight,
                          roomsByFloor: inventory.roomsByFloor, assignRoom: { assignRoom($0, to: device.id) },
                          editDevice: { editLight(device.id) })
        } else {
            matterControls(device)
        }
        #else
        matterControls(device)
        #endif
    }

    private func matterControls(_ device: HomeDevice) -> some View {
        MatterDeviceView(device: device, roomsByFloor: inventory.roomsByFloor,
                         toggleAppearance: toggleAppearance, assignRoom: { assignRoom($0, to: device.id) },
                         editDevice: { editLight(device.id) })
    }

    private func editLight(_ id: UUID) {
        if let device = inventory.devices.first(where: { $0.id == id }) {
            editor = .device(device)
        }
    }

    private func assignRoom(_ room: RoomLocation?, to id: UUID) {
        var next = inventory
        guard let index = next.devices.firstIndex(where: { $0.id == id }),
              room.map({ next.roomsByFloor[$0.floor]?.contains($0.name) == true }) ?? true else { return }
        next.layout = next.roomsByFloor
        next.devices[index].roomLocation = room
        save(next)
    }

    private func saveTuyaLight(id: String, name: String) -> Bool {
        let discoveryIdentity = SmartLifeDiscovery.identity(for: id)
        var next = inventory
        if let index = next.devices.firstIndex(where: {
            $0.tuyaDeviceID == id || $0.discoveryIdentity == discoveryIdentity
        }) {
            next.devices[index].tuyaDeviceID = id
            next.devices[index].kind = .light
        } else {
            next.devices.append(HomeDevice(name: name, discoveryIdentity: discoveryIdentity, tuyaDeviceID: id))
        }
        return save(next)
    }

    private func deleteDevice(_ device: HomeDevice) {
        var next = inventory
        next.devices.removeAll { $0.id == device.id }
        for index in next.moods.indices {
            next.moods[index].brightness.removeValue(forKey: device.id)
        }
        save(next)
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


private struct MatterDeviceView: View {
    let device: HomeDevice
    let roomsByFloor: [String: [String]]
    let toggleAppearance: () -> Void
    let assignRoom: (RoomLocation?) -> Void
    let editDevice: () -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        BoopScreen(title: device.name, back: { dismiss() }, toggleAppearance: toggleAppearance) {
            Button("Edit light", systemImage: "pencil", action: editDevice)
                .labelStyle(.iconOnly)
                .frame(minWidth: 44, minHeight: 44)
        } content: {
            Form {
                if let light = device.matterLight { MatterLightControls(light: light) }
                LightRoomSection(roomsByFloor: roomsByFloor, room: device.roomLocation, assign: assignRoom)
            }
        }
    }
}
