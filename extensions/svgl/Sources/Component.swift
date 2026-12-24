import ExtensionKit
import Foundation

/// The code Raycast's Svgl extension writes for each framework.
enum Component: String, CaseIterable {
    case tsx, jsx, vue, vueJS, svelte, svelteJS, angular, astro

    var title: String {
        switch self {
        case .tsx: "TSX Component"
        case .jsx: "JSX Component"
        case .vue: "Vue Component (TypeScript)"
        case .vueJS: "Vue Component (JavaScript)"
        case .svelte: "Svelte Component (TypeScript)"
        case .svelteJS: "Svelte Component (JavaScript)"
        case .angular: "Angular Component"
        case .astro: "Astro Component"
        }
    }

    /// `name` is the logo's title.
    func code(for svg: String, name: String) async throws -> String {
        switch self {
        case .tsx, .jsx: return try await Self.react(svg, name: name, typescript: self == .tsx)
        case .vue, .vueJS:
            let (body, styles) = Self.split(svg)
            return """
                <script setup\(self == .vue ? #" lang="ts""# : "")></script>
                <template>
                \(body)
                </template>
                """ + (styles.isEmpty ? "" : "\n<style scoped>\n\(styles)\n</style>")
        case .svelte, .svelteJS:
            let (body, styles) = Self.split(svg)
            return "<script\(self == .svelte ? #" lang="ts""# : "")></script>\n\(body)"
                + (styles.isEmpty ? "" : "\n<style>\n\(styles)\n</style>")
        case .angular:
            let selector = name.lowercased().split { !$0.isLetter && !$0.isNumber }.joined(separator: "-")
            let type = name.split { !$0.isLetter && !$0.isNumber }.map { $0.prefix(1).uppercased() + $0.dropFirst() }
                .joined()
            let sized = svg.replacing(/<svg([^>]*)>/, maxReplacements: 1) {
                #"<svg\#($0.1) [attr.width]="size.width" [attr.height]="size.height">"#
            }
            return """
                import { Component, Input } from '@angular/core';

                @Component({
                  selector: 'svg-\(selector)',
                  standalone: true,
                  template: `
                    \(sized.trimmingCharacters(in: .whitespacesAndNewlines))
                  `,
                })
                export class \(type)Component {
                  @Input({ required: true }) size!: { width: number; height: number };
                }
                """
        case .astro:
            return svg.replacing(/<svg([^>]*)>/, maxReplacements: 1) {
                let attributes = $0.1.replacing(/\s+(width|height)=("[^"]*"|'[^']*')/, with: "")
                return "<svg\(attributes) {...Astro.props}>"
            }.trimmingCharacters(in: .whitespacesAndNewlines)
        }
    }

    /// The markup without its `<?xml?>` line and styles, and the styles.
    private static func split(_ svg: String) -> (body: String, styles: String) {
        let style = /<style[^>]*>([\s\S]*?)<\/style>/
        let body = svg.replacing(/<\?xml[^>]*\?>/, with: "").replacing(style, with: "")
        return (
            body.trimmingCharacters(in: .whitespacesAndNewlines),
            svg.matches(of: style).map { String($0.1) }.joined(separator: "\n")
        )
    }

    /// Only svgl's website can write these.
    private static func react(_ svg: String, name: String, typescript: Bool) async throws -> String {
        struct Body: Encodable {
            let code: String
            let name: String
            let typescript: Bool
        }
        struct Reply: Decodable {
            let data: String
        }
        var request = URLRequest(url: URL(string: "https://svgl.app/api/svgs/svgr")!)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONEncoder().encode(Body(code: svg, name: name, typescript: typescript))
        return try JSONDecoder().decode(Reply.self, from: await Web.data(for: request)).data
    }

    /// Gives a file's ids its name, so two logos in one page don't share gradients.
    static func prefixingIDs(in svg: String, from file: URL) -> String {
        let prefix = file.deletingPathExtension().lastPathComponent.replacing("-", with: "_")
        return svg.replacing(/\bid="([^"]+)"/) { #"id="\#(prefix)-\#($0.1)""# }
            .replacing(/url\(#([^")]+)\)/) { "url(#\(prefix)-\($0.1))" }
            .replacing(/href="#([^"]+)"/) { ##"href="#\##(prefix)-\##($0.1)""## }
    }
}
