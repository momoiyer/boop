import CryptoKit
import Foundation
import Matter
import Security

@MainActor
final class MatterController: NSObject {
    static let shared = MatterController()

    private static let supportedLightTypes: Set<UInt32> = [0x0100, 0x0101, 0x010C, 0x010D]
    private let store = MatterStore.shared
    private var localController: MTRDeviceController?
    private var commissioning: Commissioning?
    private var commissioningTimeout: Task<Void, Never>?

    private struct Commissioning {
        let node: UInt64
        let continuation: CheckedContinuation<UInt64, Error>
    }

    enum ControllerError: LocalizedError {
        case busy
        case unavailable
        case noAttestationRoots
        case commissioningFailed
        case commissioningTimedOut
        case unsupportedLight
        case randomBytes(OSStatus)

        var errorDescription: String? {
            switch self {
            case .busy: "Wait for the current Matter setup to finish."
            case .unavailable: "Boop couldn’t reopen its Matter controller."
            case .noAttestationRoots: "This build needs trusted Matter device certificates before it can pair a light."
            case .commissioningFailed: "Boop couldn’t finish Matter setup. Check that the light is still in pairing mode."
            case .commissioningTimedOut: "Matter setup timed out. Make sure the light is powered and try again."
            case .unsupportedLight: "This device doesn’t expose a supported Matter light."
            case .randomBytes: "Boop couldn’t generate the Matter controller’s credentials."
            }
        }
    }

    func commission(_ payload: MTRSetupPayload) async throws -> UInt64 {
        guard commissioning == nil else { throw ControllerError.busy }
        guard !attestationRoots.isEmpty else { throw ControllerError.noAttestationRoots }
        try Task.checkCancellation()
        let controller = try activeController()
        let node = UInt64.random(in: 1...0x7FFF_FFFF_FFFF_FFFF)

        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                commissioning = Commissioning(node: node, continuation: continuation)
                commissioningTimeout = Task { @MainActor in
                    do {
                        try await Task.sleep(for: .seconds(120))
                        cancelCommissioning(node: node, reason: ControllerError.commissioningTimedOut)
                    } catch {
                        // Completion cancels the timeout.
                    }
                }
                do {
                    try controller.setupCommissioningSession(with: payload, newNodeID: NSNumber(value: node))
                } catch {
                    finishCommissioning(.failure(error))
                }
            }
        } onCancel: {
            Task { @MainActor in
                self.cancelCommissioning(node: node, reason: CancellationError())
            }
        }
    }

    func lightEndpoint(nodeID: UInt64) async throws -> UInt16 {
        let device = try device(nodeID: nodeID)
        guard let root = MTRBaseClusterDescriptor(device: device, endpointID: 0, queue: .main) else {
            throw ControllerError.unsupportedLight
        }
        let parts = try await root.readAttributePartsList()
        for part in parts {
            guard let number = part as? NSNumber, let endpoint = UInt16(exactly: number.uint64Value),
                  endpoint != 0 else { continue }
            guard let descriptor = MTRBaseClusterDescriptor(device: device, endpointID: number, queue: .main) else { continue }
            let types = try await descriptor.readAttributeDeviceTypeList()
            if types.contains(where: { value in
                guard let type = value as? MTRDescriptorClusterDeviceTypeStruct else { return false }
                return Self.supportedLightTypes.contains(type.deviceType.uint32Value)
            }) {
                return endpoint
            }
        }
        throw ControllerError.unsupportedLight
    }

    func readPower(nodeID: UInt64, endpoint: UInt16) async throws -> Bool {
        let cluster = try powerCluster(nodeID: nodeID, endpoint: endpoint)
        let value = try await cluster.readAttributeOnOff()
        return value.boolValue
    }

    func writePower(_ on: Bool, nodeID: UInt64, endpoint: UInt16) async throws {
        let cluster = try powerCluster(nodeID: nodeID, endpoint: endpoint)
        if on {
            try await cluster.on(with: nil)
        } else {
            try await cluster.off(with: nil)
        }
    }

    func identify(nodeID: UInt64, endpoint: UInt16) async throws {
        let device = try device(nodeID: nodeID)
        guard let cluster = MTRBaseClusterIdentify(device: device, endpointID: NSNumber(value: endpoint), queue: .main) else {
            throw ControllerError.unsupportedLight
        }
        let params = MTRIdentifyClusterIdentifyParams()
        params.identifyTime = 3
        try await cluster.identify(with: params)
    }

    func shutdown() {
        if let commissioning {
            cancelCommissioning(node: commissioning.node, reason: CancellationError())
        }
        stopController()
    }

    private func stopController() {
        let controller = localController
        localController = nil
        controller?.shutdown()
        let factory = MTRDeviceControllerFactory.sharedInstance()
        if factory.isRunning { factory.stop() }
    }

    private func device(nodeID: UInt64) throws -> MTRBaseDevice {
        MTRBaseDevice(nodeID: NSNumber(value: nodeID), controller: try activeController())
    }

    private func powerCluster(nodeID: UInt64, endpoint: UInt16) throws -> MTRBaseClusterOnOff {
        guard let cluster = MTRBaseClusterOnOff(
            device: try device(nodeID: nodeID), endpointID: NSNumber(value: endpoint), queue: .main
        ) else { throw ControllerError.unsupportedLight }
        return cluster
    }

    private var attestationRoots: [Data] {
        guard let url = Bundle.main.url(forResource: "MatterPAARoots", withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let certs = try? JSONDecoder().decode([Data].self, from: data) else { return [] }
        return certs.filter { SecCertificateCreateWithData(nil, $0 as CFData) != nil }
    }

    private func activeController() throws -> MTRDeviceController {
        if let localController, localController.isRunning { return localController }

        let identity = try loadFabricIdentity()
        let signer = try MatterSigner(rawKey: identity.signingKey)
        let parameters = MTRDeviceControllerStartupParams(
            ipk: identity.ipk, fabricID: NSNumber(value: identity.fabricID), nocSigner: signer
        )
        // CSA-reserved test vendor ID for Boop’s development build.
        parameters.vendorID = 0xFFF1
        let factory = MTRDeviceControllerFactory.sharedInstance()
        if !factory.isRunning {
            let configuration = MTRDeviceControllerFactoryParams(storage: store)
            configuration.productAttestationAuthorityCertificates = attestationRoots
            try factory.start(configuration)
        }
        guard let fabrics = factory.knownFabrics else { throw ControllerError.unavailable }
        let exists = fabrics.contains {
            $0.fabricID.uint64Value == identity.fabricID && $0.rootPublicKey == signer.publicKeyBytes
        }
        let controller = try exists
            ? factory.createController(onExistingFabric: parameters)
            : factory.createController(onNewFabric: parameters)
        controller.setDeviceControllerDelegate(self, queue: .main)
        localController = controller
        return controller
    }

    private struct FabricIdentity: Codable {
        let signingKey: Data
        let ipk: Data
        let fabricID: UInt64
    }

    private func loadFabricIdentity() throws -> FabricIdentity {
        let key = "fabric.identity"
        if let data = try store.read(key) {
            return try JSONDecoder().decode(FabricIdentity.self, from: data)
        }
        var ipk = Data(count: 16)
        let status = ipk.withUnsafeMutableBytes { buffer -> OSStatus in
            guard let baseAddress = buffer.baseAddress else { return errSecAllocate }
            return SecRandomCopyBytes(kSecRandomDefault, buffer.count, baseAddress)
        }
        guard status == errSecSuccess else { throw ControllerError.randomBytes(status) }
        let identity = FabricIdentity(
            signingKey: P256.Signing.PrivateKey().rawRepresentation, ipk: ipk,
            fabricID: UInt64.random(in: 1...UInt64.max)
        )
        if try store.insert(JSONEncoder().encode(identity), for: key) { return identity }
        guard let existing = try store.read(key) else { throw ControllerError.unavailable }
        return try JSONDecoder().decode(FabricIdentity.self, from: existing)
    }

    private func cancelCommissioning(node: UInt64, reason: Error) {
        guard commissioning?.node == node else { return }
        finishCommissioning(.failure(reason), cancelNode: node)
    }

    private func finishCommissioning(_ result: Result<UInt64, Error>, cancelNode: UInt64? = nil) {
        let current = commissioning
        commissioning = nil
        commissioningTimeout?.cancel()
        commissioningTimeout = nil
        if let cancelNode {
            try? localController?.cancelCommissioning(forNodeID: NSNumber(value: cancelNode))
        }
        if case .failure = result {
            stopController()
        }
        current?.continuation.resume(with: result)
    }
}

extension MatterController: @preconcurrency MTRDeviceControllerDelegate {
    func controller(_ controller: MTRDeviceController, statusUpdate status: MTRCommissioningStatus) {
        if controller === localController, status == .failed, let commissioning {
            cancelCommissioning(node: commissioning.node, reason: ControllerError.commissioningFailed)
        }
    }

    func controller(_ controller: MTRDeviceController, commissioningSessionEstablishmentDone error: Error?) {
        guard controller === localController, let commissioning else { return }
        if let error {
            finishCommissioning(.failure(error))
            return
        }
        do {
            try controller.commissionNode(withID: NSNumber(value: commissioning.node),
                                          commissioningParams: MTRCommissioningParameters())
        } catch {
            cancelCommissioning(node: commissioning.node, reason: error)
        }
    }

    func controller(_ controller: MTRDeviceController, commissioningComplete error: Error?, nodeID: NSNumber?) {
        guard controller === localController, let commissioning else { return }
        if let error {
            finishCommissioning(.failure(error))
        } else if nodeID?.uint64Value == commissioning.node {
            finishCommissioning(.success(commissioning.node))
        } else {
            finishCommissioning(.failure(ControllerError.commissioningFailed))
        }
    }
}

private final class MatterSigner: NSObject, MTRKeypair {
    private let privateKey: P256.Signing.PrivateKey
    private let securityPublicKey: SecKey
    let publicKeyBytes: Data

    init(rawKey: Data) throws {
        let privateKey = try P256.Signing.PrivateKey(rawRepresentation: rawKey)
        let publicKeyBytes = privateKey.publicKey.x963Representation
        let attributes: [String: Any] = [
            kSecAttrKeyType as String: kSecAttrKeyTypeECSECPrimeRandom,
            kSecAttrKeyClass as String: kSecAttrKeyClassPublic,
            kSecAttrKeySizeInBits as String: 256
        ]
        guard let publicKey = SecKeyCreateWithData(publicKeyBytes as CFData, attributes as CFDictionary, nil) else {
            throw MatterController.ControllerError.unavailable
        }
        self.privateKey = privateKey
        self.securityPublicKey = publicKey
        self.publicKeyBytes = publicKeyBytes
    }

    func copyPublicKey() -> SecKey { securityPublicKey }
    func publicKey() -> Unmanaged<SecKey> { .passUnretained(securityPublicKey) }

    func signMessageECDSA_DER(_ message: Data) -> Data {
        (try? privateKey.signature(for: message).derRepresentation) ?? Data()
    }
}
