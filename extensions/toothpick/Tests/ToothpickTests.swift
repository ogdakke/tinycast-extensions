import ExtensionKit
import Foundation
import Testing

@testable import toothpick

struct ToothpickTests {
    @Test(arguments: [
        (4, 6, "headphones"), (5, 0x10, "keyboard"), (5, 0x20, "computermouse"), (5, 2, "gamecontroller"),
        (31, 0, "dot.radiowaves.left.and.right"),
    ])
    func picksASymbol(_ major: Int, _ minor: Int, _ symbol: String) {
        #expect(Bluetooth.symbol(major: major, minor: minor) == symbol)
    }

    @Test func keepsFavoritesInOrder() throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "toothpick-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let favorites = Favorites(file: StoredFile("favorites.json", in: folder))
        try favorites.add("a")
        try favorites.add("b")
        try favorites.add("a")
        #expect(favorites.addresses == ["b", "a"])
        try favorites.add("a", first: true)
        try favorites.remove("b")
        #expect(favorites.addresses == ["a"])
    }
}
