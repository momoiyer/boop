import Darwin
import Foundation

enum SmartLifeDiscovery {
    private static let ports: [UInt16] = [6666, 6667, 7000]

    enum ScanError: Error {
        case listenerUnavailable
    }

    static func scan(for duration: Duration = .seconds(20)) async throws -> [String] {
        let listeners = ports.compactMap(openListener)
        defer { listeners.forEach { _ = close($0) } }
        guard !listeners.isEmpty else { throw ScanError.listenerUnavailable }

        var descriptors = listeners.map { pollfd(fd: $0, events: Int16(POLLIN), revents: 0) }
        let clock = ContinuousClock()
        let deadline = clock.now.advanced(by: duration)
        var addresses = Set<String>()

        while clock.now < deadline {
            try Task.checkCancellation()
            let ready = poll(&descriptors, nfds_t(descriptors.count), 150)
            if ready < 0 {
                if errno == EINTR { continue }
                throw ScanError.listenerUnavailable
            }
            for descriptor in descriptors where descriptor.revents & Int16(POLLIN) != 0 {
                if let address = readAnnouncement(descriptor.fd) {
                    addresses.insert(address)
                }
            }
        }

        try Task.checkCancellation()
        return addresses.sorted { $0.localizedStandardCompare($1) == .orderedAscending }
    }

    private static func openListener(port: UInt16) -> Int32? {
        let descriptor = socket(AF_INET, SOCK_DGRAM, IPPROTO_UDP)
        guard descriptor >= 0 else { return nil }

        var reuse: Int32 = 1
        _ = setsockopt(descriptor, SOL_SOCKET, SO_REUSEADDR, &reuse, socklen_t(MemoryLayout.size(ofValue: reuse)))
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
            close(descriptor)
            return nil
        }
        return descriptor
    }

    private static func readAnnouncement(_ descriptor: Int32) -> String? {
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
        return String(cString: address)
    }
}
