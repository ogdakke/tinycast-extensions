import Foundation
import Testing

@testable import search_mdn

struct SearchMDNTests {
    @Test func escapesTheQuery() {
        #expect(
            DocsSearch.url(for: "a & b", language: "en-US").absoluteString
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

    @Test func findsAPagesSource() {
        #expect(
            Article.source(of: "/en-US/docs/Web/CSS/Reference/Selectors/::before")?.absoluteString
                == "https://raw.githubusercontent.com/mdn/content/main/files/en-us/web/css/reference/selectors/_doublecolon_before/index.md")
        #expect(
            Article.source(of: "/fr/docs/Web/CSS/gap")?.absoluteString
                == "https://raw.githubusercontent.com/mdn/translated-content/main/files/fr/web/css/gap/index.md")
        #expect(Article.source(of: "/en-US/blog/x") == nil)
    }

    @Test func turnsASourceIntoPlainMarkdown() {
        let source = """
            ---
            title: "Array: map()"
            slug: x
            ---

            {{JSRef}}

            See {{jsxref("Array/forEach", "forEach")}}, {{jsxref("Array/some")}}, {{ cssxref('gap') }},
            {{HTMLElement("div")}} and {{Glossary("falsy")}} in [the guide](/en-US/docs/Guide#a) or [below](#b).

            - `thisArg` {{optional_inline}}
              - : A value.

            > [!NOTE]
            > Careful.

            ```js-nolint interactive-example
            {{kept}}
            ```

            ```css hidden
            body {}
            ```

            {{Specifications}}
            """
        let expected = """
            # Array: map()

            See `forEach`, `Array.some`, `gap`,
            `<div>` and falsy in [the guide](https://developer.mozilla.org/en-US/docs/Guide#a) or [below](https://developer.mozilla.org/en-US/docs/Map/#b).

            - `thisArg` (optional)
              - A value.

            > **Note:**
            > Careful.

            ```js
            {{kept}}
            ```

            *Open the page in your browser to see this part.*
            """
        #expect(Article.markdown(from: source, at: "/en-US/docs/Map") == expected)
    }

    @Test func turnsHTMLIntoMarkdown() {
        let source = """
            Press <kbd>Esc</kbd> below 2<sup>53</sup>, not `<kbd>`.

            <table class="properties">
              <tbody>
                <tr>
                  <th scope="row">Permitted <br />content</th>
                  <td><a
                    href="/en-US/docs/Flow">Flow</a
                  >, <code>&#x3C;p></code></td>
                </tr>
              </tbody>
            </table>

            <table>
              <thead><tr><th>Sign</th><th>Meaning</th></tr></thead>
              <tbody>
                <tr><td rowspan="2"><code><em>x</em>|<em>y</em></code></td><td><p>Either</p></td></tr>
                <tr><td>Both <pre class="hidden">a</pre
                >{{EmbedLiveSample("a", 200, 40)}}</td></tr>
              </tbody>
            </table>
            """
        let expected = """
            Press `Esc` below 2^53, not `<kbd>`.

            - **Permitted content:** [Flow](https://developer.mozilla.org/en-US/docs/Flow), `<p>`

            | Sign | Meaning |
            | --- | --- |
            | `x\\|y` | Either |
            |  | Both |
            """
        #expect(Article.markdown(from: source, at: "/en-US/docs/Map") == expected)
    }

    @Test func readsBrowserSupport() throws {
        let json = """
            {"doc": {"baseline": {"baseline": false, "support": {"chrome": "120", "safari": false}}}}
            """
        let support = try #require(
            try JSONDecoder().decode(Support.Page.self, from: Data(json.utf8)).doc.baseline)
        #expect(support.level == nil)
        #expect(support.versions == ["chrome": "120", "safari": nil])
        // Baseline and all seven browsers: the ones MDN leaves out say No.
        #expect(support.metadata.count == 8)
    }
}
