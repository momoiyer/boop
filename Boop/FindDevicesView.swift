import SwiftUI

struct FindDevicesView: View {
    var devices: [HomeDevice]
    var addDevice: (HomeDevice) -> Bool

    @State private var scanID = UUID()
    @State private var status = ScanStatus.searching
    @State private var selected: SmartLifeCandidate?
    @State private var added = Set<String>()

    private enum ScanStatus {
        case searching
        case finished([SmartLifeCandidate])
        case failed
    }

    var body: some View {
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
                    ForEach(candidates) { candidate in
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
                case .failed:
                    Label("Couldn’t start the scan", systemImage: "exclamationmark.circle")
                    Text("Try scanning again.")
                        .foregroundStyle(.secondary)
                }
            } header: {
                Text("Nearby devices")
            } footer: {
                Text("Compare the device ID ending with the Virtual ID in Smart Life’s Device Information. You can assign a room later.")
            }
        }
        .navigationTitle("Find Devices")
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                if case .searching = status {
                    EmptyView()
                } else {
                    Button("Scan again") { scanID = UUID() }
                }
            }
        }
        .task(id: scanID) {
            status = .searching
            do {
                let candidates = try await SmartLifeDiscovery.scan()
                try Task.checkCancellation()
                status = .finished(candidates)
            } catch is CancellationError {
                return
            } catch {
                status = .failed
            }
        }
        .sheet(item: $selected) { candidate in
            DeviceEditor(device: candidate.device) { device in
                if addDevice(device) {
                    added.insert(candidate.id)
                    selected = nil
                }
            }
        }
    }
}
