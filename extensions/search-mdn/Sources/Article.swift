import Foundation

/// An MDN page as Markdown, read from the repositories MDN is built from.
enum Article {
    static func url(of path: String) -> URL? { URL(string: "https://developer.mozilla.org\(path)") }

    /// `/en-US/docs/Web/CSS/:hover` lives in `files/en-us/web/css/_colon_hover/index.md`.
    static func source(of path: String) -> URL? {
        guard let match = path.wholeMatch(of: /\/([A-Za-z-]+)\/docs\/(.+)/) else { return nil }
        let locale = match.1.lowercased()
        let folder = match.2.lowercased()
            .replacing("::", with: "_doublecolon_").replacing(":", with: "_colon_")
            .replacing("*", with: "_star_").replacing("?", with: "_question_")
        let repository = locale == "en-us" ? "content" : "translated-content"
        return URL(
            string: "https://raw.githubusercontent.com/mdn/\(repository)/main/files/\(locale)/\(folder)/index.md")
    }

    /// Turns MDN's front matter, macros and code labels into plain Markdown.
    static func markdown(from source: String, at path: String) -> String {
        var lines = source.replacing("\r\n", with: "\n").split(separator: "\n", omittingEmptySubsequences: false)[...]
        var output: [String] = []
        if lines.first == "---", let end = lines.dropFirst().firstIndex(of: "---") {
            if let title = lines[..<end].first(where: { $0.hasPrefix("title: ") }) {
                output.append("# \(title.dropFirst(7).trimmingCharacters(in: CharacterSet(charactersIn: "\"'")))\n")
            }
            lines = lines[(end + 1)...]
        }
        var text: [Substring] = []
        var fence: (ticks: Substring, isHidden: Bool)?
        for line in lines {
            let mark = line.prefixMatch(of: /( *)(`{3,})(.*)/)
            if let open = fence {
                if !open.isHidden { output.append(String(line)) }
                if let mark, mark.2 == open.ticks, mark.3.isEmpty { fence = nil }
            } else if let mark {
                output.append(prose(text.joined(separator: "\n"), at: path))
                text = []
                let labels = mark.3.split(separator: " ")
                fence = (mark.2, labels.contains("hidden"))
                let language = labels.first.map { $0.replacing("-nolint", with: "") } ?? ""
                if fence?.isHidden == false { output.append("\(mark.1)\(mark.2)\(language)") }
            } else {
                text.append(line)
            }
        }
        output.append(prose(text.joined(separator: "\n"), at: path))
        return output.joined(separator: "\n").replacing(/\n{3,}/, with: "\n\n")
    }

    private static func prose(_ text: String, at path: String) -> String {
        let page = url(of: path + "/")
        return
            text
            .replacing(/\{\{\s*([\w-]+)\s*(?:\((.*?)\))?\s*\}\}/) { match in
                expand(match.1.lowercased(), match.2.map(arguments) ?? [])
            }
            .replacing(/> \[!([A-Z]+)\]/) { "> **\($0.1.capitalized):**" }
            // A definition: MDN writes it as a nested item that starts with a colon.
            .replacing(/- : /, with: "- ")
            .replacing(/\]\(((?:\/|#|\.)[^)\s]*|[^)\s:]+)\)/) { match in
                "](\(URL(string: String(match.1), relativeTo: page)?.absoluteString ?? String(match.1)))"
            }
    }

    private static func arguments(_ text: Substring) -> [String] {
        text.matches(of: /"([^"]*)"|'([^']*)'/).map { String($0.1 ?? $0.2 ?? "") }
    }

    /// The text a macro stands for. Sidebars, demos and anything unknown are left out.
    private static func expand(_ macro: String, _ arguments: [String]) -> String {
        let target = arguments.first ?? ""
        let label = arguments.dropFirst().first.flatMap { $0.isEmpty ? nil : $0 }
        return switch macro {
        case "cssxref", "domxref", "httpheader", "httpmethod", "httpstatus", "svgattr", "csp":
            "`\(label ?? target)`"
        case "jsxref": "`\(label ?? target.replacing("/", with: "."))`"
        case "htmlelement", "svgelement", "mathmlelement": "`\(label ?? "<\(target)>")`"
        case "glossary": label ?? target
        case "optional_inline": "(optional)"
        case "readonlyinline": "(read-only)"
        case "deprecated_inline": "(deprecated)"
        case "experimental_inline": "(experimental)"
        case "non-standard_inline": "(non-standard)"
        case "deprecated_header": "> **Deprecated.** Avoid it in new code."
        case "seecompattable": "> **Experimental.** Check browser support before you use it."
        case "non-standard_header": "> **Non-standard.** It may not work everywhere."
        case "securecontext_header": "> Works only in secure contexts (HTTPS)."
        case "compat", "specifications", "cssinfo", "csssyntax": "*Open the page in your browser to see this part.*"
        default: ""
        }
    }
}
