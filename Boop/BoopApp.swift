import SwiftUI

@main
struct BoopApp: App {
    @AppStorage("appearance") private var appearance = "Light"

    var body: some Scene {
        WindowGroup {
            HomeView()
                .preferredColorScheme(appearance == "System" ? nil : appearance == "Dark" ? .dark : .light)
                .tint(Color(red: 0.61, green: 0.28, blue: 0.19))
        }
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
