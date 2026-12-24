import Foundation

/// An sRGB color.
struct Color: Codable, Equatable, Sendable {
    enum Format: String, CaseIterable {
        case hex
        case lowercaseHex = "hex-lowercase"
        case bareHex = "hex-without-#"
        case rgb
        case rgbPercent = "rgb-%"
        case hsl, hsv, oklch

        var title: String {
            switch self {
            case .hex: "Hex"
            case .lowercaseHex: "Lowercase Hex"
            case .bareHex: "Hex Without #"
            case .rgbPercent: "RGB %"
            default: rawValue.uppercased()
            }
        }
    }

    let red: UInt8
    let green: UInt8
    let blue: UInt8

    init(red: UInt8, green: UInt8, blue: UInt8) {
        self.red = red
        self.green = green
        self.blue = blue
    }

    init?(hex: String) {
        guard hex.wholeMatch(of: /#[0-9A-Fa-f]{6}/) != nil, let value = Int(hex.dropFirst(), radix: 16)
        else { return nil }
        self.init(red: UInt8(value >> 16), green: UInt8(value >> 8 & 0xFF), blue: UInt8(value & 0xFF))
    }

    /// Reads hex with or without `#`, `rgb()` and `hsl()`.
    init?(text: String) {
        let text = text.trimmingCharacters(in: .whitespaces).lowercased()
        let digits = text.hasPrefix("#") ? text.dropFirst() : text[...]
        if digits.count == 3 || digits.count == 6, digits.allSatisfy(\.isHexDigit) {
            self.init(hex: "#" + (digits.count == 3 ? digits.map { "\($0)\($0)" }.joined() : String(digits)))
            return
        }
        guard let match = text.wholeMatch(of: /(rgb|hsl)a?\((.+)\)/) else { return nil }
        let parts = match.2.split { ", /".contains($0) }.map(String.init)
        // `Double` also reads `nan` and `inf`, which no byte can hold.
        let values = parts.compactMap { Double($0.replacing(/(%|deg)$/, with: "")) }.filter(\.isFinite)
        guard parts.count == values.count, (3...4).contains(values.count) else { return nil }
        if match.1 == "hsl" {
            self.init(hue: values[0], saturation: values[1] / 100, lightness: values[2] / 100)
        } else {
            let bytes = zip(parts, values).prefix(3).map { part, value in
                Self.byte(part.hasSuffix("%") ? value / 100 : value / 255)
            }
            self.init(red: bytes[0], green: bytes[1], blue: bytes[2])
        }
    }

    private init(hue: Double, saturation: Double, lightness: Double) {
        let hue = (hue.truncatingRemainder(dividingBy: 360) + 360).truncatingRemainder(dividingBy: 360)
        let (saturation, lightness) = (min(max(saturation, 0), 1), min(max(lightness, 0), 1))
        func channel(_ offset: Double) -> UInt8 {
            let k = (offset + hue / 30).truncatingRemainder(dividingBy: 12)
            let reach = saturation * min(lightness, 1 - lightness)
            return Self.byte(lightness - reach * max(-1, min(k - 3, 9 - k, 1)))
        }
        self.init(red: channel(0), green: channel(8), blue: channel(4))
    }

    private static func byte(_ value: Double) -> UInt8 { UInt8((min(max(value, 0), 1) * 255).rounded()) }

    var hex: String { String(format: "#%02X%02X%02X", red, green, blue) }

    func text(as format: Format) -> String {
        switch format {
        case .hex: return hex
        case .rgb: return "rgb(\(red), \(green), \(blue))"
        case .lowercaseHex: return hex.lowercased()
        case .bareHex: return String(hex.dropFirst())
        case .rgbPercent:
            let (r, g, b) = components
            return String(format: "rgb(%.0f%%, %.0f%%, %.0f%%)", r * 100, g * 100, b * 100)
        case .hsv:
            let high = max(red, green, blue)
            let saturation = high == 0 ? 0 : 1 - Double(min(red, green, blue)) / Double(high)
            return String(
                format: "hsv(%.0f, %.0f%%, %.0f%%)", hsl.0, saturation * 100, Double(high) / 255 * 100)
        case .hsl:
            let (hue, saturation, lightness) = hsl
            return String(format: "hsl(%.0f, %.0f%%, %.0f%%)", hue, saturation * 100, lightness * 100)
        case .oklch:
            let (lightness, chroma, hue) = oklch
            return String(format: "oklch(%.1f%% %.3f %.1f)", lightness * 100, chroma, hue)
        }
    }

    private var components: (Double, Double, Double) {
        (Double(red) / 255, Double(green) / 255, Double(blue) / 255)
    }

    private var hsl: (Double, Double, Double) {
        let (r, g, b) = components
        let high = max(r, g, b)
        let low = min(r, g, b)
        let range = high - low
        let lightness = (high + low) / 2
        guard range > 0 else { return (0, 0, lightness) }
        let sector =
            high == r ? (g - b) / range + (g < b ? 6 : 0) : high == g ? (b - r) / range + 2 : (r - g) / range + 4
        // 359.6 would print as 360.
        let hue = (sector * 60).rounded().truncatingRemainder(dividingBy: 360)
        return (hue, range / (1 - abs(2 * lightness - 1)), lightness)
    }

    /// Björn Ottosson's sRGB to Oklab matrices, https://bottosson.github.io/posts/oklab/
    private var oklch: (Double, Double, Double) {
        func linear(_ value: Double) -> Double {
            value <= 0.04045 ? value / 12.92 : pow((value + 0.055) / 1.055, 2.4)
        }
        let (r, g, b) = (linear(components.0), linear(components.1), linear(components.2))
        let l = cbrt(0.4122214708 * r + 0.5363325363 * g + 0.0514459929 * b)
        let m = cbrt(0.2119034982 * r + 0.6806995451 * g + 0.1073969566 * b)
        let s = cbrt(0.0883024619 * r + 0.2817188376 * g + 0.6299787005 * b)
        let lightness = 0.2104542553 * l + 0.7936177850 * m - 0.0040720468 * s
        let a = 1.9779984951 * l - 2.4285922050 * m + 0.4505937099 * s
        let bb = 0.0259040371 * l + 0.7827717662 * m - 0.8086757660 * s
        let chroma = hypot(a, bb)
        // A gray's hue is rounding noise.
        guard chroma >= 0.0005 else { return (lightness, 0, 0) }
        let hue = atan2(bb, a) * 180 / .pi
        return (lightness, chroma, hue < 0 ? hue + 360 : hue)
    }
}
