import SwiftUI

struct FindDevicesView: View {
    var devices: [HomeDevice]
    var toggleAppearance: () -> Void

    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var scheme
    var addDevice: (HomeDevice) -> Bool

    @State private var scanID = UUID()
    @State private var status = ScanStatus.searching
    @State private var selected: SmartLifeCandidate?
    @State private var showIdentityLookup = false
    @State private var virtualID = ""
    @State private var identityFilter = ""
    @State private var added = Set<String>()

    private enum ScanStatus {
        case searching
        case finished([SmartLifeCandidate])
        case failed(String)
    }

    var body: some View {
        BoopScreen(title: "Scan devices", back: { dismiss() }, toggleAppearance: toggleAppearance) {
            if case .searching = status {
                EmptyView()
            } else {
                Button("Scan again", systemImage: "arrow.clockwise") { scanID = UUID() }
                    .labelStyle(.iconOnly)
                    .frame(minWidth: 44, minHeight: 44)
            }
        } content: {
            List {
                Section {
                    switch status {
                    case .searching:
                        HStack(spacing: 12) {
                            ProgressView()
                            Text("Listening for devices…")
                        }
                    case .finished(let candidates):
                        if candidates.isEmpty {
                            Label("No devices heard", systemImage: "wifi.slash")
                            Text("Join your home Wi-Fi and make sure Boop has Local Network access, then scan again.")
                                .foregroundStyle(.secondary)
                        }
                        let matches = candidates.filter { matchesID($0) }
                        if !candidates.isEmpty {
                            Button("Match Device ID", systemImage: "number") { showIdentityLookup = true }
                            if !identityFilter.isEmpty {
                                Button("Show all devices") { identityFilter = "" }
                                if matches.isEmpty {
                                    Text("No scanned device matches that ID.").foregroundStyle(.secondary)
                                }
                            }
                        }
                        ForEach(matches) { candidate in
                            let isAdded = added.contains(candidate.id) || devices.contains(where: candidate.matches)
                            Button {
                                selected = candidate
                            } label: {
                                HStack {
                                    VStack(alignment: .leading, spacing: 4) {
                                        Text(candidate.name ?? "Possible Smart Life device")
                                            .foregroundStyle(.primary)
                                        Text(candidate.address)
                                            .font(.subheadline.monospacedDigit())
                                            .foregroundStyle(.secondary)
                                        if let suffix = candidate.idSuffix {
                                            Text("Device ID ends in \(suffix)")
                                                .font(.caption)
                                                .foregroundStyle(.secondary)
                                        }
                                        if let product = candidate.product {
                                            Text("Product ID: \(product)")
                                                .font(.caption)
                                                .foregroundStyle(.secondary)
                                        }
                                    }
                                    Spacer()
                                    if isAdded {
                                        Label("Added", systemImage: "checkmark")
                                            .font(.subheadline)
                                    } else {
                                        Image(systemName: "chevron.right")
                                            .font(.caption.weight(.semibold))
                                            .foregroundStyle(.secondary)
                                            .accessibilityHidden(true)
                                    }
                                }
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .disabled(isAdded)
                        }
                    case .failed(let message):
                        Label("Couldn’t start the scan", systemImage: "exclamationmark.circle")
                        Text(message)
                            .foregroundStyle(.secondary)
                    }
                } header: {
                    Text("Nearby devices")
                } footer: {
                    Text("Compare the device ID ending with the Virtual ID in Smart Life’s Device Information. You can assign a room later.")
                }
                .listRowBackground(BoopPalette.surface(scheme))
            }
            .listStyle(.insetGrouped)
        }
        .task(id: scanID) {
            status = .searching
            do {
                let candidates = try await SmartLifeDiscovery.scan()
                try Task.checkCancellation()
                status = .finished(candidates)
            } catch is CancellationError {
                return
            } catch SmartLifeDiscovery.ScanError.portsInUse {
                status = .failed("The Wi-Fi discovery listener is busy. Quit and reopen Boop, then open Find Devices first.")
            } catch SmartLifeDiscovery.ScanError.accessDenied {
                status = .failed("Check that Boop has Local Network access in iPhone Settings.")
            } catch {
                status = .failed("The Wi-Fi discovery listener couldn’t open. Try scanning again.")
            }
        }
        .alert("Match Device ID", isPresented: $showIdentityLookup) {
            TextField("Last four characters", text: $virtualID)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
            Button("Cancel", role: .cancel) {}
            Button("Find match") {
                identityFilter = String(virtualID.trimmingCharacters(in: .whitespacesAndNewlines).suffix(4))
                virtualID = ""
            }
            .disabled(virtualID.trimmingCharacters(in: .whitespacesAndNewlines).count < 4)
        } message: {
            Text("In Smart Life, open the device’s Device Information and enter the last four characters of its Virtual ID.")
        }
        .sheet(item: $selected) { candidate in
            DeviceEditor(device: candidate.device, toggleAppearance: toggleAppearance) { device in
                if addDevice(device) {
                    added.insert(candidate.id)
                    selected = nil
                }
            }
        }
    }

    private func matchesID(_ candidate: SmartLifeCandidate) -> Bool {
        identityFilter.isEmpty
            || candidate.idSuffix?.caseInsensitiveCompare(identityFilter) == .orderedSame
    }
}
