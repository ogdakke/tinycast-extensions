import ExtensionKit
import Foundation

/// The browser support in a page's `index.json`.
struct Support: Decodable {
    struct Page: Decodable {
        struct Document: Decodable {
            let baseline: Support?
        }

        let doc: Document
    }

    /// `high`, `low`, or nil when some main browser lacks the feature.
    let level: String?
    let since: String?
    /// The first version by browser id, or nil without support.
    let versions: [String: String?]

    private enum CodingKeys: String, CodingKey {
        case level = "baseline"
        case since = "baseline_low_date"
        case versions = "support"
    }

    /// MDN writes `false` in place of a missing text.
    private struct Text: Decodable {
        let value: String?

        init(from decoder: any Decoder) throws {
            value = try? decoder.singleValueContainer().decode(String.self)
        }
    }

    init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        level = try container.decodeIfPresent(Text.self, forKey: .level)?.value
        since = try container.decodeIfPresent(Text.self, forKey: .since)?.value
        versions = (try container.decodeIfPresent([String: Text].self, forKey: .versions) ?? [:]).mapValues(\.value)
    }

    private static let browsers = [
        ("chrome", "Chrome"), ("edge", "Edge"), ("firefox", "Firefox"), ("safari", "Safari"),
        ("chrome_android", "Chrome on Android"), ("firefox_android", "Firefox on Android"),
        ("safari_ios", "Safari on iOS"),
    ]

    var metadata: [ExtensionUI.Detail.Metadata] {
        let (title, color): (String, ExtensionUI.Color) =
            switch level {
            case "high": ("Widely available", .green)
            case "low": ("Newly available", .blue)
            default: ("Limited availability", .orange)
            }
        return [.tags(label: "Baseline", values: [.init(title: title, color: color)])]
            + (since.map { [.text(label: "Available since", value: $0)] } ?? [])
            + Self.browsers.compactMap { id, name in
                versions[id].map { .text(label: name, value: $0 ?? "No") }
            }
    }
}
