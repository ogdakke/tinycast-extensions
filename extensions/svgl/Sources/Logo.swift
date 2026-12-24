import Foundation

/// One entry of https://api.svgl.app.
struct Logo: Codable, Equatable, Sendable {
    /// A file for both themes, or one for each.
    enum Artwork: Codable, Equatable, Sendable {
        case single(URL)
        case themed(light: URL, dark: URL)

        private enum CodingKeys: String, CodingKey {
            case light, dark
        }

        init(from decoder: any Decoder) throws {
            if let url = try? decoder.singleValueContainer().decode(URL.self) {
                self = .single(url)
                return
            }
            let container = try decoder.container(keyedBy: CodingKeys.self)
            self = .themed(
                light: try container.decode(URL.self, forKey: .light),
                dark: try container.decode(URL.self, forKey: .dark))
        }

        func encode(to encoder: any Encoder) throws {
            switch self {
            case .single(let url):
                var container = encoder.singleValueContainer()
                try container.encode(url)
            case .themed(let light, let dark):
                var container = encoder.container(keyedBy: CodingKeys.self)
                try container.encode(light, forKey: .light)
                try container.encode(dark, forKey: .dark)
            }
        }

        var light: URL {
            switch self {
            case .single(let url), .themed(let url, _): url
            }
        }

        var dark: URL? {
            if case .themed(_, let dark) = self { dark } else { nil }
        }
    }

    let id: Int
    let title: String
    let categories: [String]
    let route: Artwork
    let wordmark: Artwork?
    let url: URL?
    let brandURL: URL?

    private enum CodingKeys: String, CodingKey {
        case id, title, route, wordmark, url
        case categories = "category"
        case brandURL = "brandUrl"
    }

    init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(Int.self, forKey: .id)
        title = try container.decode(String.self, forKey: .title)
        categories =
            try (try? container.decode([String].self, forKey: .categories))
            ?? [container.decode(String.self, forKey: .categories)]
        route = try container.decode(Artwork.self, forKey: .route)
        wordmark = try container.decodeIfPresent(Artwork.self, forKey: .wordmark)
        url = try? container.decode(URL.self, forKey: .url)
        brandURL = try? container.decode(URL.self, forKey: .brandURL)
    }

    /// The logo's name in svgl's shadcn/ui registry.
    var shadcnName: String {
        title.folding(options: .diacriticInsensitive, locale: nil).lowercased()
            .split { !($0.isASCII && ($0.isLetter || $0.isNumber)) }.joined(separator: "-")
    }
}
