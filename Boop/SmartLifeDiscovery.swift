import CommonCrypto
import CryptoKit
import Darwin
import Foundation

struct SmartLifeCandidate: Identifiable {
    let address: String
    let identity: String?
    let idSuffix: String?
    let name: String?
    let product: String?
    let version: String?

    var id: String { identity ?? address }

    var device: HomeDevice {
        HomeDevice(
            name: name ?? "",
            kind: .other,
            lastDiscoveredAddress: address,
            discoveryIdentity: identity,
            discoveryName: name,
            discoveryIDSuffix: idSuffix,
            discoveryProduct: product,
            discoveryVersion: version
        )
    }

    func matches(_ device: HomeDevice) -> Bool {
        guard let identity else { return false }
        return device.discoveryIdentity == identity
    }
}

enum SmartLifeDiscovery {
    // The public key used to read discovery advertisements, separate from device control keys.
    private static let announcementKey = Data(Insecure.MD5.hash(data: Data("yGAdlopoPVldABfn".utf8)))
    static func identity(for deviceID: String) -> String {
        SHA256.hash(data: Data(deviceID.utf8)).description
    }

    private static let ports: [UInt16] = [6666, 6667, 7000]

    enum ScanError: Error {
        case listenerUnavailable
        case portsInUse
        case accessDenied
    }

    static func scan(for duration: Duration = .seconds(20)) async throws -> [SmartLifeCandidate] {
        let opened = ports.map(openListener)
        let listeners = opened.compactMap(\.descriptor)
        defer { listeners.forEach { _ = close($0) } }
        if listeners.isEmpty {
            let errors = opened.map(\.error)
            if errors.contains(EADDRINUSE) { throw ScanError.portsInUse }
            if errors.contains(EACCES) || errors.contains(EPERM) { throw ScanError.accessDenied }
            throw ScanError.listenerUnavailable
        }

        var descriptors = listeners.map { pollfd(fd: $0, events: Int16(POLLIN), revents: 0) }
        let clock = ContinuousClock()
        let deadline = clock.now.advanced(by: duration)
        var candidates: [String: SmartLifeCandidate] = [:]

        while clock.now < deadline {
            try Task.checkCancellation()
            let ready = poll(&descriptors, nfds_t(descriptors.count), 150)
            if ready < 0 {
                if errno == EINTR { continue }
                throw ScanError.listenerUnavailable
            }
            for descriptor in descriptors where descriptor.revents & Int16(POLLIN) != 0 {
                if let candidate = readAnnouncement(descriptor.fd) {
                    if candidate.identity != nil || candidates[candidate.address] == nil {
                        candidates[candidate.address] = candidate
                    }
                }
            }
        }

        try Task.checkCancellation()
        var unique: [String: SmartLifeCandidate] = [:]
        for candidate in candidates.values.sorted(by: { $0.address < $1.address }) {
            unique[candidate.id] = candidate
        }
        return unique.values.sorted {
            $0.address.localizedStandardCompare($1.address) == .orderedAscending
        }
    }

    private static func openListener(port: UInt16) -> (descriptor: Int32?, error: Int32) {
        let descriptor = socket(AF_INET, SOCK_DGRAM, IPPROTO_UDP)
        guard descriptor >= 0 else { return (nil, errno) }

        var reuse: Int32 = 1
        _ = setsockopt(descriptor, SOL_SOCKET, SO_REUSEADDR, &reuse, socklen_t(MemoryLayout.size(ofValue: reuse)))
        _ = setsockopt(descriptor, SOL_SOCKET, SO_REUSEPORT, &reuse, socklen_t(MemoryLayout.size(ofValue: reuse)))
        var endpoint = sockaddr_in()
        endpoint.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        endpoint.sin_family = sa_family_t(AF_INET)
        endpoint.sin_port = port.bigEndian
        endpoint.sin_addr = in_addr(s_addr: INADDR_ANY)

        let bound = withUnsafePointer(to: &endpoint) { pointer in
            pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                bind(descriptor, $0, socklen_t(MemoryLayout<sockaddr_in>.size))
            }
        }
        guard bound == 0, fcntl(descriptor, F_SETFL, O_NONBLOCK) == 0 else {
            let failure = errno
            close(descriptor)
            return (nil, failure)
        }
        return (descriptor, 0)
    }

    private static func readAnnouncement(_ descriptor: Int32) -> SmartLifeCandidate? {
        var payload = [UInt8](repeating: 0, count: 4096)
        var sender = sockaddr_in()
        var senderLength = socklen_t(MemoryLayout<sockaddr_in>.size)
        let count = withUnsafeMutablePointer(to: &sender) { pointer in
            pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                recvfrom(descriptor, &payload, payload.count, 0, $0, &senderLength)
            }
        }

        guard count >= 16, sender.sin_family == sa_family_t(AF_INET),
              payload.prefix(4).elementsEqual([0, 0, 0x55, 0xAA])
                || payload.prefix(4).elementsEqual([0, 0, 0x66, 0x99])
        else { return nil }

        var address = [CChar](repeating: 0, count: Int(INET_ADDRSTRLEN))
        guard inet_ntop(AF_INET, &sender.sin_addr, &address, socklen_t(address.count)) != nil else {
            return nil
        }
        return candidate(from: Data(payload.prefix(count)), address: String(cString: address))
    }

    static func candidate(from packet: Data, address: String) -> SmartLifeCandidate? {
        let bytes = Data(packet)
        let payload: Data?
        if bytes.starts(with: [0, 0, 0x55, 0xAA]) {
            guard bytes.count >= 28, bytes.suffix(4).elementsEqual([0, 0, 0xAA, 0x55]),
                  declaredLength(bytes, offset: 12) == bytes.count - 16 else { return nil }
            let content = Data(bytes[20..<(bytes.count - 8)])
            payload = content.first == 0x7B ? content : decryptLegacy(content)
        } else if bytes.starts(with: [0, 0, 0x66, 0x99]) {
            guard bytes.count >= 50, bytes.suffix(4).elementsEqual([0, 0, 0x99, 0x66]),
                  declaredLength(bytes, offset: 14) == bytes.count - 22 else { return nil }
            let end = bytes.count - 4
            payload = try? AES.GCM.open(
                AES.GCM.SealedBox(combined: bytes[18..<end]),
                using: SymmetricKey(data: announcementKey),
                authenticating: bytes[4..<18]
            )
        } else {
            return nil
        }

        let json = payload.map { data in
            let start = data.starts(with: [0, 0, 0, 0, 0x7B]) ? 4 : 0
            let end = data.lastIndex { $0 != 0 }.map { $0 + 1 } ?? 0
            return Data(data[start..<end])
        }
        let info = json.flatMap { try? JSONDecoder().decode(Announcement.self, from: $0) }
        return SmartLifeCandidate(
            address: address,
            identity: info?.gwId.flatMap { $0.isEmpty ? nil : identity(for: $0) },
            idSuffix: info?.gwId.flatMap { $0.count >= 4 ? String($0.suffix(4)) : nil },
            name: info?.name.flatMap { $0.isEmpty ? nil : $0 },
            product: info?.productKey.flatMap { $0.isEmpty ? nil : $0 },
            version: info?.version.flatMap { $0.isEmpty ? nil : $0 }
        )
    }

    private struct Announcement: Decodable {
        var gwId: String?
        var name: String?
        var productKey: String?
        var version: String?
    }

    private static func declaredLength(_ bytes: Data, offset: Int) -> Int {
        bytes[offset..<(offset + 4)].reduce(0) { ($0 << 8) | Int($1) }
    }

    private static func decryptLegacy(_ payload: Data) -> Data? {
        guard !payload.isEmpty, payload.count.isMultiple(of: kCCBlockSizeAES128) else { return nil }
        var result = Data(count: payload.count + kCCBlockSizeAES128)
        let capacity = result.count
        var written = 0
        let status = result.withUnsafeMutableBytes { output in
            announcementKey.withUnsafeBytes { key in
                payload.withUnsafeBytes { input in
                    CCCrypt(
                        CCOperation(kCCDecrypt), CCAlgorithm(kCCAlgorithmAES),
                        CCOptions(kCCOptionECBMode | kCCOptionPKCS7Padding),
                        key.baseAddress, announcementKey.count, nil,
                        input.baseAddress, payload.count,
                        output.baseAddress, capacity, &written
                    )
                }
            }
        }
        return status == kCCSuccess ? result.prefix(written) : nil
    }
}
