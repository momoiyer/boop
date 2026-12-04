import SwiftUI

@main
struct BoopApp: App {
    var body: some Scene {
        WindowGroup { BoopRootView() }
    }
}

private struct BoopRootView: View {
    @State private var isDark = UserDefaults.standard.string(forKey: "appearance") == "Dark"

    var body: some View {
        let scheme: ColorScheme = isDark ? .dark : .light
        HomeView(isDark: isDark, toggleAppearance: toggleAppearance)
            .environment(\.colorScheme, scheme)
            .preferredColorScheme(scheme)
            .tint(isDark
                  ? Color(red: 0.97, green: 0.73, blue: 0.60)
                  : Color(red: 0.61, green: 0.28, blue: 0.19))
    }

    private func toggleAppearance() {
        isDark.toggle()
        UserDefaults.standard.set(isDark ? "Dark" : "Light", forKey: "appearance")
    }
}

enum DeviceKind: String, Codable, CaseIterable, Identifiable {
    case light = "Light"
    case feeder = "Pet feeder"
    case litter = "Litter box"
    case camera = "Camera"
    case other = "Other"

    var id: Self { self }

    var icon: String {
        switch self {
        case .light: "lightbulb"
        case .feeder: "pawprint"
        case .litter: "tray"
        case .camera: "video"
        case .other: "powerplug"
        }
    }
}

struct HomeDevice: Codable, Identifiable {
    var id = UUID()
    var name = ""
    var floor = ""
    var room = ""
    var kind = DeviceKind.light
    var lastDiscoveredAddress: String?
    var discoveryIdentity: String?
    var discoveryName: String?
    var discoveryIDSuffix: String?
    var discoveryProduct: String?
    var discoveryVersion: String?
}

struct HomeMood: Codable, Identifiable {
    var id = UUID()
    var name = ""
    var brightness: [UUID: Double] = [:]
}

struct HomeInventory: Codable {
    var devices: [HomeDevice] = []
    var moods: [HomeMood] = []
    var layout: [String: [String]]?

    var roomsByFloor: [String: [String]] {
        var rooms = layout ?? [:]
        for device in devices where !device.floor.isEmpty && !device.room.isEmpty {
            if !rooms[device.floor, default: []].contains(device.room) {
                rooms[device.floor, default: []].append(device.room)
            }
        }
        return rooms
    }
}

enum LayoutChange {
    case saveFloor(previous: String?, name: String)
    case saveRoom(previousFloor: String?, previousRoom: String?, floor: String, name: String)
    case deleteFloor(String)
    case deleteRoom(floor: String, name: String)
}

extension HomeInventory {
    mutating func apply(_ change: LayoutChange) {
        var rooms = roomsByFloor
        switch change {
        case .saveFloor(let previous, let name):
            if let previous {
                rooms[name] = rooms.removeValue(forKey: previous) ?? []
                for index in devices.indices where devices[index].floor == previous {
                    devices[index].floor = name
                }
            } else {
                rooms[name] = []
            }
        case .saveRoom(let previousFloor, let previousRoom, let floor, let name):
            if let previousFloor, let previousRoom {
                rooms[previousFloor]?.removeAll { $0 == previousRoom }
                for index in devices.indices
                where devices[index].floor == previousFloor && devices[index].room == previousRoom {
                    devices[index].floor = floor
                    devices[index].room = name
                }
            }
            rooms[floor, default: []].append(name)
        case .deleteFloor(let floor):
            rooms.removeValue(forKey: floor)
            unassignDevices(on: floor)
        case .deleteRoom(let floor, let name):
            rooms[floor]?.removeAll { $0 == name }
            unassignDevices(on: floor, in: name)
        }
        layout = rooms
    }

    private mutating func unassignDevices(on floor: String, in room: String? = nil) {
        for index in devices.indices
        where devices[index].floor == floor && (room == nil || devices[index].room == room) {
            devices[index].floor = ""
            devices[index].room = ""
        }
    }
}
