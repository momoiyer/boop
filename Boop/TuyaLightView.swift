import SwiftUI

#if canImport(ThingSmartHomeKit)
import ThingSmartHomeKit

struct TuyaLightView: View {
    let device: HomeDevice?
    let toggleAppearance: () -> Void
    let savePairing: (String, String) -> Bool
    var roomsByFloor: [String: [String]] = [:]
    var assignRoom: (RoomLocation?) -> Void = { _ in }
    var editDevice: (() -> Void)? = nil

    @StateObject private var session = TuyaLightSession()
    @State private var editingSDKSettings = false
    @State private var appKey = ""
    @State private var appSecret = ""
    @State private var useHotspot = false
    @AppStorage("boopPairingNetwork") private var network = ""
    @State private var password = ""
    @State private var openNetwork = false

    private var canPair: Bool { !network.isEmpty && (openNetwork || !password.isEmpty) }
    private var pairingPassword: String { openNetwork ? "" : password }
    @State private var hue = 0.08
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        BoopScreen(title: device?.name ?? (session.pairedID == nil ? "Pair a light" : session.pairedName),
                   back: { dismiss() }, toggleAppearance: toggleAppearance) {
            if let editDevice {
                Button("Edit light", systemImage: "pencil", action: editDevice)
                    .labelStyle(.iconOnly)
                    .frame(minWidth: 44, minHeight: 44)
            }
        } content: {
            Form {
                if session.needsRelaunch {
                    Section("SDK settings updated") {
                        Text("Quit and reopen Boop to use the new SDK settings.")
                    }
                    .listRowBackground(BoopPalette.surface(colorScheme))
                } else if !session.configured || editingSDKSettings {
                    Section {
                        TextField("iOS AppKey", text: $appKey)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                        SecureField("iOS AppSecret", text: $appSecret)
                        Button("Save SDK settings") {
                            if session.configure(key: appKey, secret: appSecret) {
                                appKey = ""
                                appSecret = ""
                                editingSDKSettings = false
                            }
                        }
                        .disabled(appKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ||
                                  appSecret.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                        if editingSDKSettings {
                            Button("Cancel", role: .cancel) {
                                appKey = ""
                                appSecret = ""
                                editingSDKSettings = false
                            }
                        }
                    } header: {
                        Text("Boop’s Tuya SDK")
                    } footer: {
                        Text("Use the iOS values from Boop’s Get Key tab. Boop stores them in this iPhone’s Keychain.")
                    }
                    .listRowBackground(BoopPalette.surface(colorScheme))
                } else if let deviceID = device?.tuyaDeviceID ?? session.pairedID {
                    Section {
                        Button("Turn on", systemImage: "lightbulb.fill") { session.setPower(true, id: deviceID) }
                        Button("Turn off", systemImage: "lightbulb") { session.setPower(false, id: deviceID) }
                        if session.supportsColor {
                            Slider(value: $hue, in: 0...1) {
                                Text("Color hue")
                            }
                            .tint(Color(hue: hue, saturation: 0.85, brightness: 0.9))
                            Button("Set color", systemImage: "paintpalette") {
                                session.setColor(hue, id: deviceID)
                            }
                            Button("Switch to white", systemImage: "sun.max") {
                                session.setWhite(id: deviceID)
                            }
                        }
                        Button("Refresh connection", systemImage: "arrow.clockwise") {
                            session.refresh(id: deviceID)
                        }
                    } header: {
                        Text("Light controls")
                    } footer: {
                        Text("Commands use your home Wi-Fi. Color controls appear when the light reports a supported color format.")
                    }
                    .disabled(session.busy)
                    .listRowBackground(BoopPalette.surface(colorScheme))
                } else {
                    Section {
                        TextField("Network name (SSID)", text: $network)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                        if !openNetwork {
                            SecureField("Home Wi-Fi password", text: $password)
                                .textInputAutocapitalization(.never)
                                .autocorrectionDisabled()
                        }
                        Toggle("Network has no password", isOn: $openNetwork)
                            .disabled(session.readyToPair)
                        if !canPair && !network.isEmpty && !session.nearbyDevices.isEmpty {
                            Text("Enter your home Wi-Fi password to pair.")
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                        }
                        if useHotspot {
                            if session.readyToPair {
                                Text("Join the bulb’s temporary Wi-Fi in iPhone Settings, then return here.")
                                Button("Start pairing") {
                                    session.pair(network: network, password: pairingPassword)
                                }
                                .disabled(!canPair)
                            } else {
                                Button("Prepare pairing") { session.preparePairing() }
                                    .disabled(!canPair)
                            }
                        } else {
                            Button(session.scanningNearby ? "Looking nearby…" : "Find nearby lights",
                                   systemImage: "dot.radiowaves.left.and.right") { session.scanNearby() }
                                .disabled(session.scanningNearby)
                            ForEach(session.nearbyDevices) { candidate in
                                Button("Pair \(candidate.label)") {
                                    session.pairNearby(candidate, network: network, password: pairingPassword)
                                }
                                .disabled(!canPair)
                                Button("Check Wi-Fi for \(candidate.label)", systemImage: "wifi") {
                                    session.checkNearbyWiFi(candidate, network: network)
                                }
                                .disabled(network.isEmpty)
                            }
                        }
                        if !session.readyToPair {
                            Button(useHotspot ? "Use nearby discovery" : "Use hotspot setup") {
                                useHotspot.toggle()
                            }
                        }
                    } header: {
                        Text("Home Wi-Fi")
                    } footer: {
                        Text(useHotspot
                             ? "Prepare while connected to home Wi-Fi. Use hotspot setup for compatible bulbs."
                             : "Stay on your home Wi-Fi. Compatible devices appear while in pairing mode. Some bulbs require a 2.4 GHz network.")
                    }
                    .disabled(session.busy)
                    .listRowBackground(BoopPalette.surface(colorScheme))
                }

                if let device {
                    LightRoomSection(roomsByFloor: roomsByFloor, room: device.roomLocation, assign: assignRoom)
                }
                if session.configured && !session.needsRelaunch && !editingSDKSettings && !session.busy {
                    Section {
                        Button("Update SDK settings") { editingSDKSettings = true }
                    }
                    .listRowBackground(BoopPalette.surface(colorScheme))
                }
                if session.busy {
                    Section { ProgressView() }
                }
                if let message = session.message {
                    Section("Status") { Text(message) }
                        .listRowBackground(BoopPalette.surface(colorScheme))
                }
            }
            .scrollContentBackground(.hidden)
        }
        .task {
            if network.isEmpty,
               let defaultNetwork = Bundle.main.object(forInfoDictionaryKey: "BoopDefaultPairingNetwork") as? String,
               !defaultNetwork.isEmpty,
               defaultNetwork != "$(BOOP_DEFAULT_PAIRING_NETWORK)" {
                network = defaultNetwork
            }
        }
        .task(id: session.configured) {
            if session.configured, !session.needsRelaunch, let id = device?.tuyaDeviceID {
                session.refresh(id: id)
            }
        }
        .onChange(of: session.pairedID) { _, id in
            guard let id else { return }
            password = ""
            if !savePairing(id, session.pairedName) {
                session.message = "The light paired, but Boop couldn’t save it to your inventory."
            }
        }
        .onDisappear { session.onExit() }
    }
}
#endif
