import Foundation
import Matter
import MatterSupport

final class RequestHandler: MatterAddDeviceExtensionRequestHandler {
    override func selectWiFiNetwork(from wifiScanResults: [WiFiScanResult]) async throws -> WiFiNetworkAssociation {
        .defaultSystemNetwork
    }

    override func selectThreadNetwork(from threadScanResults: [ThreadScanResult]) async throws -> ThreadNetworkAssociation {
        throw SetupError.wifiLightOnly
    }

    override func commissionDevice(
        in home: MatterAddDeviceRequest.Home?,
        onboardingPayload: String,
        commissioningID: UUID
    ) async throws {
        try await commission(payload: onboardingPayload)
    }

    @MainActor
    private func commission(payload: String) async throws {
        guard try MatterPairingResult.read() == nil else { throw SetupError.pendingLight }
        let setupPayload = try MTRSetupPayload(onboardingPayload: payload)
        let controller = MatterController.shared
        defer { controller.shutdown() }
        let nodeID = try await controller.commission(setupPayload)
        try MatterPairingResult.save(nodeID: nodeID)
    }
}

private enum SetupError: LocalizedError {
    case wifiLightOnly
    case pendingLight

    var errorDescription: String? {
        switch self {
        case .wifiLightOnly: "This Boop build pairs Matter lights over Wi-Fi."
        case .pendingLight: "Finish adding the previous Matter accessory in Boop first."
        }
    }
}
