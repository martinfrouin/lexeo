import Foundation

enum DefinitionService {
    private static let maxDefinitions = 3

    static func lookup(_ word: String, language: Language) async -> String? {
        let candidates = word == word.lowercased() ? [word] : [word.lowercased(), word]
        for candidate in candidates {
            let definitions = await wiktionary(candidate, language: language)
            if !definitions.isEmpty { return format(Array(definitions.prefix(maxDefinitions))) }
        }
        return nil
    }

    private static func format(_ definitions: [String]) -> String {
        guard definitions.count > 1 else { return definitions.first ?? "" }
        return definitions.enumerated().map { "\($0.offset + 1). \($0.element)" }.joined(separator: "\n")
    }

    private static func get(_ url: URL) async -> Data? {
        var request = URLRequest(url: url)
        request.setValue("Glane/0.1 (iOS)", forHTTPHeaderField: "User-Agent")
        guard let (data, response) = try? await URLSession.shared.data(for: request),
              (response as? HTTPURLResponse)?.statusCode == 200 else { return nil }
        return data
    }

    private static func wiktionary(_ word: String, language: Language) async -> [String] {
        struct Response: Decodable {
            struct Parse: Decodable { let wikitext: String }
            let parse: Parse?
        }
        var components = URLComponents(string: "https://fr.wiktionary.org/w/api.php")!
        components.queryItems = [
            .init(name: "action", value: "parse"),
            .init(name: "page", value: word),
            .init(name: "prop", value: "wikitext"),
            .init(name: "redirects", value: "1"),
            .init(name: "format", value: "json"),
            .init(name: "formatversion", value: "2"),
        ]
        guard let url = components.url,
              let data = await get(url),
              let wikitext = try? JSONDecoder().decode(Response.self, from: data).parse?.wikitext
        else { return [] }
        return Wikitext.definitions(wikitext, language: language.rawValue)
    }
}

enum Wikitext {
    static func definitions(_ wikitext: String, language: String) -> [String] {
        var inSection = false
        var definitions: [String] = []
        for line in wikitext.split(separator: "\n") {
            if line.hasPrefix("==") && !line.hasPrefix("===") {
                inSection = line.contains("{{langue|\(language)}}")
                continue
            }
            guard inSection, line.hasPrefix("#"), let next = line.dropFirst().first, !"*:#".contains(next) else { continue }
            let cleaned = clean(String(line.dropFirst()), language: language)
            if !cleaned.isEmpty { definitions.append(cleaned) }
        }
        return definitions
    }

    static func clean(_ raw: String, language: String) -> String {
        var text = raw
        while text.contains("{{") {
            let replaced = text.replacing(#/\{\{([^{}]*)\}\}/#) { render(template: String($0.output.1), language: language) }
            if replaced == text { break }
            text = replaced
        }
        text = text.replacing(#/\[\[[^\]|]*\|([^\]]*)\]\]/#) { String($0.output.1) }
        text = text.replacing(#/\[\[([^\]]*)\]\]/#) { String($0.output.1) }
        text = text.replacing(#/<[^>]+>/#, with: "")
        text = text.replacing("'''", with: "").replacing("''", with: "")
        text = text.replacing(#/\s+/#, with: " ")
        return text.trimmingCharacters(in: .whitespaces)
    }

    private static func render(template: String, language: String) -> String {
        let parts = template.split(separator: "|", omittingEmptySubsequences: false)
            .map { $0.trimmingCharacters(in: .whitespaces) }
        guard let name = parts.first else { return "" }
        let args = parts.dropFirst().filter { !$0.contains("=") }
        if ["lien", "l", "w"].contains(name) { return args.first ?? "" }
        if args.last == language {
            let label = args.count > 1 ? args[args.count - 2] : name
            return "(\(label.prefix(1).uppercased() + label.dropFirst())) "
        }
        return ""
    }
}
