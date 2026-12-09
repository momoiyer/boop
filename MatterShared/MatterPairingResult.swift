import Foundation

enum MatterPairingResult {
    // One unfinished setup per installation. The app imports this before starting another.
    private static let key = "pairing-result"

    static func read() throws -> UInt64? {
        guard let data = try MatterStore.shared.read(key) else { return nil }
        return try JSONDecoder().decode(UInt64.self, from: data)
    }

    static func save(nodeID: UInt64) throws {
        try MatterStore.shared.write(JSONEncoder().encode(nodeID), for: key)
    }

    static func clear() throws {
        try MatterStore.shared.remove(key)
    }
}
