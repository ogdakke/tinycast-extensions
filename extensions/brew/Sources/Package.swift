import Foundation

struct Package: Codable, Equatable, Sendable {
    enum Kind: String, Codable, Sendable {
        case formula, cask
    }

    let kind: Kind
    /// What brew commands take.
    let name: String
    let title: String
    let summary: String?
    let homepage: URL?
    /// The version brew would install now.
    let version: String?
    var installedVersion: String?
    /// These two are only known for installed packages.
    var isPinned: Bool? = nil
    var isDependency: Bool? = nil

    var id: String { "\(kind.rawValue)/\(name)" }
    /// Without the tap.
    var shortName: String { name.split(separator: "/").last.map(String.init) ?? name }

    /// Best match first. Every word has to appear in the name, title or summary.
    static func search(_ packages: [Package], for query: String, limit: Int) -> [Package] {
        let words = query.lowercased().split(whereSeparator: \.isWhitespace).map(String.init)
        guard !words.isEmpty else { return [] }
        let whole = words.joined(separator: "-")
        let ranked = packages.compactMap { package -> (rank: Int, package: Package)? in
            let name = package.name.lowercased()
            let title = package.title.lowercased()
            if name == whole || title == words.joined(separator: " ") { return (0, package) }
            if name.hasPrefix(whole) { return (1, package) }
            if words.allSatisfy({ name.contains($0) || title.contains($0) }) { return (2, package) }
            let summary = package.summary?.lowercased() ?? ""
            let matches = words.allSatisfy { name.contains($0) || title.contains($0) || summary.contains($0) }
            return matches ? (3, package) : nil
        }
        return ranked.sorted {
            ($0.rank, $0.package.name.count, $0.package.name) < ($1.rank, $1.package.name.count, $1.package.name)
        }
        .prefix(limit).map(\.package)
    }
}

/// `brew info --json=v2`, and the two lists on formulae.brew.sh, which hold the same objects.
struct BrewInfo: Decodable {
    struct Formula: Decodable {
        struct Versions: Decodable {
            let stable: String?
        }

        struct Keg: Decodable {
            let version: String
            let isOnRequest: Bool?

            private enum CodingKeys: String, CodingKey {
                case version
                case isOnRequest = "installed_on_request"
            }
        }

        let name: String
        let fullName: String?
        let desc: String?
        let homepage: String?
        let versions: Versions
        let installed: [Keg]?
        let disabled: Bool?
        let pinned: Bool?
        let tap: String?
        let license: String?
        let dependencies: [String]?
        let caveats: String?

        private enum CodingKeys: String, CodingKey {
            case name, desc, homepage, versions, installed, disabled, pinned, tap, license, dependencies, caveats
            case fullName = "full_name"
        }

        var package: Package {
            .init(
                kind: .formula, name: fullName ?? name, title: name, summary: desc,
                homepage: homepage.flatMap(URL.init), version: versions.stable,
                installedVersion: installed?.last?.version, isPinned: pinned,
                isDependency: installed?.last?.isOnRequest.map { !$0 })
        }
    }

    struct Cask: Decodable {
        let token: String
        let fullToken: String?
        let name: [String]
        let desc: String?
        let homepage: String?
        let version: String?
        let installed: String?
        let disabled: Bool?
        let pinned: Bool?
        let tap: String?
        let caveats: String?

        private enum CodingKeys: String, CodingKey {
            case token, name, desc, homepage, version, installed, disabled, pinned, tap, caveats
            case fullToken = "full_token"
        }

        var package: Package {
            .init(
                kind: .cask, name: fullToken ?? token, title: name.first ?? token, summary: desc,
                homepage: homepage.flatMap(URL.init), version: version, installedVersion: installed,
                isPinned: pinned)
        }
    }

    let formulae: [Formula]
    let casks: [Cask]

    var packages: [Package] { formulae.map(\.package) + casks.map(\.package) }
}

/// `brew outdated --json=v2`.
struct BrewOutdated: Decodable {
    struct Item: Decodable {
        let name: String
        let installedVersions: [String]
        let currentVersion: String
        let pinned: Bool?

        private enum CodingKeys: String, CodingKey {
            case name, pinned
            case installedVersions = "installed_versions"
            case currentVersion = "current_version"
        }

        func package(_ kind: Package.Kind) -> Package {
            .init(
                kind: kind, name: name, title: name, summary: nil, homepage: nil, version: currentVersion,
                installedVersion: installedVersions.last, isPinned: pinned)
        }
    }

    let formulae: [Item]
    let casks: [Item]

    var packages: [Package] { formulae.map { $0.package(.formula) } + casks.map { $0.package(.cask) } }
}
