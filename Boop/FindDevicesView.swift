import SwiftUI

struct FindDevicesView: View {
    var addDevice: (HomeDevice) -> Bool

    @State private var scanID = UUID()
    @State private var status = ScanStatus.searching
    @State private var selected: Candidate?
    @State private var added = Set<String>()

    private enum ScanStatus {
        case searching
        case finished([String])
        case failed
    }

    private struct Candidate: Identifiable {
        let id: String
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
                case .finished(let addresses):
                    if addresses.isEmpty {
                        Label("No devices heard", systemImage: "wifi.slash")
                        Text("Join your home Wi-Fi and make sure Boop has Local Network access, then scan again.")
                            .foregroundStyle(.secondary)
                    }
                    ForEach(addresses, id: \.self) { address in
                        Button {
                            selected = Candidate(id: address)
                        } label: {
                            HStack {
                                VStack(alignment: .leading, spacing: 4) {
                                    Text("Possible Smart Life device")
                                        .foregroundStyle(.primary)
                                    Text(address)
                                        .font(.subheadline.monospacedDigit())
                                        .foregroundStyle(.secondary)
                                }
                                Spacer()
                                if added.contains(address) {
                                    Label("Added", systemImage: "checkmark")
                                        .font(.subheadline)
                                } else {
                                    Image(systemName: "chevron.right")
                                        .font(.caption.weight(.semibold))
                                        .accessibilityHidden(true)
                                }
                            }
                        }
                        .disabled(added.contains(address))
                    }
                case .failed:
                    Label("Couldn’t start the scan", systemImage: "exclamationmark.circle")
                    Text("Try scanning again.")
                        .foregroundStyle(.secondary)
                }
            } header: {
                Text("Nearby devices")
            } footer: {
                Text("Boop listens for Smart Life announcements. Add devices you recognize to your inventory. Control setup comes later.")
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
                let addresses = try await SmartLifeDiscovery.scan()
                try Task.checkCancellation()
                status = .finished(addresses)
            } catch is CancellationError {
                return
            } catch {
                status = .failed
            }
        }
        .sheet(item: $selected) { candidate in
            DeviceEditor(device: HomeDevice(kind: .other, lastDiscoveredAddress: candidate.id)) { device in
                if addDevice(device) {
                    added.insert(candidate.id)
                    selected = nil
                }
            }
        }
    }
}
