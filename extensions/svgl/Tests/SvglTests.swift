import Foundation
import Testing

@testable import svgl

struct SvglTests {
    private static let json = """
        [
          {"id": 0, "title": "Discord", "category": "Software",
           "route": "https://svgl.app/library/discord.svg", "url": "https://discord.com/"},
          {"id": 588, "title": "GitHub", "category": ["Software", "Devtool"],
           "route": {"light": "https://svgl.app/library/github_light.svg",
                     "dark": "https://svgl.app/library/github_dark.svg"},
           "wordmark": "https://svgl.app/library/github_wordmark.svg",
           "url": "https://github.com/", "brandUrl": "https://brand.github.com/"}
        ]
        """

    @Test func readsBothShapesOfEachField() throws {
        let logos = try JSONDecoder().decode([Logo].self, from: Data(Self.json.utf8))
        #expect(logos.map(\.categories) == [["Software"], ["Software", "Devtool"]])
        #expect(logos[0].route.dark == nil)
        #expect(logos[1].route.dark?.lastPathComponent == "github_dark.svg")
        #expect(logos[1].wordmark?.dark == nil)
        let saved = try JSONDecoder().decode([Logo].self, from: JSONEncoder().encode(logos))
        #expect(saved == logos)
    }

    @Test func aThemedLogoOffersBothFiles() throws {
        let logos = try JSONDecoder().decode([Logo].self, from: Data(Self.json.utf8))
        #expect(LogoGrid.actions(for: logos[0]).count == 4)
        #expect(LogoGrid.actions(for: logos[1]).count == 6)
        #expect(
            LogoGrid.actions(for: logos[1])[1].id == "svg https://svgl.app/library/github_dark.svg")
    }

    @Test func drawsAnSVG() async throws {
        let svg = #"<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 10 5"><rect width="10" height="5"/></svg>"#
        let png = try #require(await Thumbnails.png(from: Data(svg.utf8)))
        #expect(png.starts(with: [0x89, 0x50, 0x4E, 0x47]))
    }
}
