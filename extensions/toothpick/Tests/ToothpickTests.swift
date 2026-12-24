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
}
