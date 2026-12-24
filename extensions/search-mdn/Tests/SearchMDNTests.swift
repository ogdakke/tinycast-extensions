import Foundation
import Testing

@testable import search_mdn

struct SearchMDNTests {
    @Test func escapesTheQuery() {
        #expect(
            DocsSearch.url(for: "a & b").absoluteString
                == "https://developer.mozilla.org/api/v1/search?q=a%20%26%20b&locale=en-US")
    }

    @Test func readsTheFieldsItUses() throws {
        let json = """
            {"documents": [{"mdn_url": "/en-US/docs/Web/CSS/gap", "score": 1.5, "title": "gap",
              "locale": "en-us", "slug": "web/css/gap", "popularity": 0.1, "summary": "The gap.",
              "highlight": {"body": [], "title": []}}],
             "metadata": {"took_ms": 1, "size": 10, "page": 1, "total": {"value": 1, "relation": "eq"}},
             "suggestions": []}
            """
        let document = try #require(
            try JSONDecoder().decode(SearchResponse.self, from: Data(json.utf8)).documents.first)
        #expect(document.url?.absoluteString == "https://developer.mozilla.org/en-US/docs/Web/CSS/gap")
    }
}
