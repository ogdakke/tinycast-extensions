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
        let single = LogoGrid.actions(for: logos[0], pinnedAt: nil, of: 0).map(\.id)
        #expect(single.first == "svg light 0")
        #expect(!single.contains { $0.contains("dark") || $0.hasPrefix("wordmark") || $0.hasPrefix("brand") })
        let themed = LogoGrid.actions(for: logos[1], pinnedAt: 0, of: 2).map(\.id)
        #expect(themed.prefix(2) == ["svg light 588", "svg dark 588"])
        #expect(themed.contains("brand light 588") && themed.contains("down light 588"))
        #expect(!themed.contains("up light 588"))
    }

    @Test func pinsAndMoves() {
        #expect(LogoGrid.moving(3, "pin", in: [1, 2]) == [1, 2, 3])
        #expect(LogoGrid.moving(1, "pin", in: [1, 2]) == [1, 2])
        #expect(LogoGrid.moving(2, "up", in: [1, 2]) == [2, 1])
        #expect(LogoGrid.moving(2, "down", in: [1, 2]) == [1, 2])
        #expect(LogoGrid.moving(1, "unpin", in: [1, 2]) == [2])
    }

    @Test func writesComponents() async throws {
        let svg = #"<?xml version="1.0"?><svg width="10" viewBox="0 0 1 1"><style>.a{}</style><path/></svg>"#
        let vue = try await Component.vue.code(for: svg, name: "X")
        #expect(
            vue == """
                <script setup lang="ts"></script>
                <template>
                <svg width="10" viewBox="0 0 1 1"><path/></svg>
                </template>
                <style scoped>
                .a{}
                </style>
                """)
        let astro = try await Component.astro.code(for: #"<svg width="10" stroke-width="2"></svg>"#, name: "X")
        #expect(astro == #"<svg stroke-width="2" {...Astro.props}></svg>"#)
        let angular = try await Component.angular.code(for: "<svg></svg>", name: "Visual Studio")
        #expect(angular.contains("svg-visual-studio") && angular.contains("class VisualStudioComponent"))
    }

    @Test func prefixesIDs() {
        let svg = ##"<g id="a"/><path fill="url(#a)"/><use href="#a"/>"##
        #expect(
            Component.prefixingIDs(in: svg, from: URL(string: "https://svgl.app/library/x-y.svg")!)
                == ##"<g id="x_y-a"/><path fill="url(#x_y-a)"/><use href="#x_y-a"/>"##)
    }

    @Test func drawsAnSVG() async throws {
        let svg = #"<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 10 5"><rect width="10" height="5"/></svg>"#
        let png = try #require(await Thumbnails.png(from: Data(svg.utf8)))
        #expect(png.starts(with: [0x89, 0x50, 0x4E, 0x47]))
    }
}
