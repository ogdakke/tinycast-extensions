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
    /// The first version by browser id. One without support is missing or nil.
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
        var metadata: [ExtensionUI.Detail.Metadata] = [
            .tags(label: "Baseline", values: [.init(title, color: color)])
        ]
        if let since { metadata.append(.text(label: "Available since", value: since)) }
        guard !versions.isEmpty else { return metadata }
        for (id, name) in Self.browsers {
            // MDN leaves out a browser without support.
            metadata.append(.text(label: name, value: versions[id].flatMap(\.self) ?? "No"))
        }
        return metadata
    }
}
