import MatterSupport
import SwiftUI

struct MatterSetupView: View {
    var toggleAppearance: () -> Void
    var addLight: (String, MatterLightAddress) -> Bool

    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var scheme
    @State private var light: MatterLightAddress?
    @State private var name = ""
    @State private var busy = false
    @State private var error: String?
    @State private var hasPendingSetup = false
    @State private var confirmClearSetup = false

    var body: some View {
        BoopScreen(title: "Matter light", back: { if !busy { dismiss() } }, toggleAppearance: toggleAppearance) {
            EmptyView()
        } content: {
            List {
                if let light {
                    MatterLightControls(light: light)
                        .listRowBackground(BoopPalette.surface(scheme))
                    Section("Name your light") {
                        TextField("Light name", text: $name)
                        Button("Save light") { save(light) }
                            .disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    }
                    .listRowBackground(BoopPalette.surface(scheme))
                } else {
                    Section {
                        Text("Put a Matter-over-Wi-Fi light in pairing mode and have its Matter setup code ready.")
                        if busy {
                            ProgressView("Setting up light…")
                        } else {
                            Button(hasPendingSetup ? "Retry light check" : "Open Matter setup", systemImage: "qrcode.viewfinder") {
                                Task { await pair() }
                            }
                            .disabled(!hasPendingSetup && !MatterAddDeviceRequest.isSupported)
                        }
                    } footer: {
                        if !MatterAddDeviceRequest.isSupported {
                            Text("Use a compatible iPhone for Matter setup.")
                        }
                    }
                    .listRowBackground(BoopPalette.surface(scheme))
                }

                if let error {
                    Section {
                        Text(error).foregroundStyle(.secondary)
                        if light == nil && hasPendingSetup {
                            Button("Clear unfinished setup", role: .destructive) {
                                confirmClearSetup = true
                            }
                        }
                    }
                    .listRowBackground(BoopPalette.surface(scheme))
                }
            }
            .listStyle(.insetGrouped)
        }
        .navigationBarBackButtonHidden(true)
        .task { await restorePendingLight() }
        .alert("Clear unfinished setup?", isPresented: $confirmClearSetup) {
            Button("Cancel", role: .cancel) {}
            Button("Clear setup", role: .destructive, action: clearSetup)
        } message: {
            Text("This clears the pending record in Boop. The accessory may need its pairing mode reopened before you can try again.")
        }
    }

    @MainActor
    private func pair() async {
        guard !busy else { return }
        busy = true
        error = nil
        defer { busy = false }
        do {
            if try MatterPairingResult.read() == nil {
                MatterController.shared.shutdown()
                let topology = MatterAddDeviceRequest.Topology(
                    ecosystemName: "Boop",
                    homes: [.init(displayName: "Home")]
                )
                try await MatterAddDeviceRequest(topology: topology).perform()
            }
            try await loadLight()
            if light == nil {
                self.error = "The setup sheet closed before Boop received a paired light."
            }
        } catch {
            self.error = (error as? LocalizedError)?.errorDescription ?? "Matter setup couldn’t finish. Check that the light is in pairing mode and that Boop has local network access."
        }
    }

    @MainActor
    private func restorePendingLight() async {
        guard !busy else { return }
        busy = true
        defer { busy = false }
        do {
            try await loadLight()
        } catch {
            self.error = "Boop couldn’t finish checking the paired accessory. Make sure the light is powered on and try setup again."
        }
    }

    @MainActor
    private func loadLight() async throws {
        let pending = try MatterPairingResult.read()
        hasPendingSetup = pending != nil
        guard let nodeID = pending else { return }
        let endpoint = try await MatterController.shared.lightEndpoint(nodeID: nodeID)
        light = MatterLightAddress(nodeID: nodeID, endpoint: endpoint)
    }

    private func clearSetup() {
        do {
            try MatterPairingResult.clear()
            hasPendingSetup = false
            error = nil
        } catch {
            self.error = "Boop couldn’t clear the unfinished setup. Try again."
        }
    }

    private func save(_ light: MatterLightAddress) {
        let trimmedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedName.isEmpty, addLight(trimmedName, light) else { return }
        do {
            try MatterPairingResult.clear()
            dismiss()
        } catch {
            self.error = "The light was saved, but Boop couldn’t clear the setup record. Tap Save light to retry."
        }
    }
}

struct MatterLightControls: View {
    let light: MatterLightAddress
    @State private var isOn: Bool?
    @State private var busy = false
    @State private var status: String?

    var body: some View {
        Section("Matter controls") {
            if let isOn {
                LabeledContent("Power", value: isOn ? "On" : "Off")
                Button(isOn ? "Turn off" : "Turn on", systemImage: "power") {
                    Task { await run { try await MatterController.shared.writePower(
                        !isOn, nodeID: light.nodeID, endpoint: light.endpoint
                    ) } }
                }
            }
            Button("Identify light", systemImage: "lightbulb") {
                Task { await run(identifying: true) { try await MatterController.shared.identify(
                    nodeID: light.nodeID, endpoint: light.endpoint
                ) } }
            }
            Button("Refresh power", systemImage: "arrow.clockwise") {
                Task { await run {} }
            }
            if busy { ProgressView() }
            if let status { Text(status).font(.subheadline).foregroundStyle(.secondary) }
        }
        .disabled(busy)
        .task { await run {} }
    }

    @MainActor
    private func run(identifying: Bool = false, command: () async throws -> Void) async {
        guard !busy else { return }
        busy = true
        status = nil
        defer { busy = false }
        do {
            try await command()
            if identifying { status = "Identify signal sent. Look for the light’s response." }
            isOn = try await MatterController.shared.readPower(nodeID: light.nodeID, endpoint: light.endpoint)
        } catch {
            isOn = nil
            status = "The light didn’t confirm the command. Check its power and Wi-Fi, then refresh."
        }
    }
}
