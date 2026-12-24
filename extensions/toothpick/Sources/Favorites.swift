import ExtensionKit

/// The favorite devices' addresses, in order.
struct Favorites: Sendable {
    let file: StoredFile<[String]>

    var addresses: [String] { file.load() ?? [] }

    func add(_ address: String, first: Bool = false) throws {
        let others = addresses.filter { $0 != address }
        try file.save(first ? [address] + others : others + [address])
    }

    func remove(_ address: String) throws {
        try file.save(addresses.filter { $0 != address })
    }
}
