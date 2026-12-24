import Testing

@testable import color_picker

struct ColorTests {
    @Test(arguments: [
        ("#FF0000", "rgb(255, 0, 0)", "hsl(0, 100%, 50%)", "oklch(62.8% 0.258 29.2)"),
        ("#0000FF", "rgb(0, 0, 255)", "hsl(240, 100%, 50%)", "oklch(45.2% 0.313 264.1)"),
        ("#FFFFFF", "rgb(255, 255, 255)", "hsl(0, 0%, 100%)", "oklch(100.0% 0.000 0.0)"),
        ("#000000", "rgb(0, 0, 0)", "hsl(0, 0%, 0%)", "oklch(0.0% 0.000 0.0)"),
        ("#808080", "rgb(128, 128, 128)", "hsl(0, 0%, 50%)", "oklch(60.0% 0.000 0.0)"),
    ])
    func formats(_ hex: String, _ rgb: String, _ hsl: String, _ oklch: String) throws {
        let color = try #require(Color(hex: hex))
        #expect(color.text(as: .hex) == hex)
        #expect(color.text(as: .rgb) == rgb)
        #expect(color.text(as: .hsl) == hsl)
        #expect(color.text(as: .oklch) == oklch)
    }

    @Test(arguments: ["", "FF0000", "#FFF", "#GG0000", "#FF00001"])
    func refusesOtherText(_ text: String) {
        #expect(Color(hex: text) == nil)
    }

    @Test(arguments: [
        ("#ff6363", "#FF6363"), ("FF6363", "#FF6363"), ("#f63", "#FF6633"), ("rgb(255, 99, 99)", "#FF6363"),
        ("rgb(100% 0% 0% / 0.5)", "#FF0000"), ("hsl(240, 100%, 50%)", "#0000FF"), ("hsl(-120deg 100% 50%)", "#0000FF"),
    ])
    func readsTypedColors(_ text: String, _ hex: String) {
        #expect(Color(text: text)?.hex == hex)
    }

    @Test(arguments: ["", "red", "rgb(1, 2)", "rgb(a, b, c)", "rgb(nan, nan, nan)", "hsl(inf, 1, 1)", "#12345"])
    func refusesTypedText(_ text: String) {
        #expect(Color(text: text) == nil)
    }

    @Test func writesTheOtherFormats() throws {
        let color = try #require(Color(hex: "#FF6363"))
        #expect(color.text(as: .lowercaseHex) == "#ff6363")
        #expect(color.text(as: .bareHex) == "FF6363")
        #expect(color.text(as: .rgbPercent) == "rgb(100%, 39%, 39%)")
        #expect(color.text(as: .hsv) == "hsv(0, 61%, 100%)")
    }

    @Test func pickingAColorAgainMovesItFirst() throws {
        let red = Color(red: 255, green: 0, blue: 0)
        let blue = Color(red: 0, green: 0, blue: 255)
        #expect(ColorHistory.adding(red, to: [blue, red]) == [red, blue])
    }
}
