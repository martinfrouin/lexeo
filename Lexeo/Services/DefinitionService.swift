import Foundation

struct Lookup {
    let definition: String
    let example: String?
}

enum DefinitionService {
    private static let maxDefinitions = 3

    static func lookup(_ word: String, language: Language) async -> Lookup? {
        let candidates = word == word.lowercased() ? [word] : [word.lowercased(), word]
        for candidate in candidates {
            guard let wikitext = await wikitext(candidate) else { continue }
            let entry = Wikitext.entry(wikitext, language: language.rawValue)
            if !entry.definitions.isEmpty {
                return Lookup(definition: format(Array(entry.definitions.prefix(maxDefinitions))), example: entry.example)
            }
        }
        return nil
    }

    private static func format(_ definitions: [String]) -> String {
        guard definitions.count > 1 else { return definitions.first ?? "" }
        return definitions.enumerated().map { "\($0.offset + 1). \($0.element)" }.joined(separator: "\n")
    }

    private static func wikitext(_ word: String) async -> String? {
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
        guard let url = components.url else { return nil }
        var request = URLRequest(url: url)
        request.setValue("Lexeo/0.1 (iOS)", forHTTPHeaderField: "User-Agent")
        guard let (data, response) = try? await URLSession.shared.data(for: request),
              (response as? HTTPURLResponse)?.statusCode == 200 else { return nil }
        return try? JSONDecoder().decode(Response.self, from: data).parse?.wikitext
    }
}

enum Wikitext {
    static func entry(_ wikitext: String, language: String) -> (definitions: [String], example: String?) {
        var inSection = false
        var definitions: [String] = []
        var firstDefinitionBlock: [String] = []
        for line in wikitext.split(separator: "\n").map(String.init) {
            if line.hasPrefix("=") {
                if line.hasPrefix("==") && !line.hasPrefix("===") {
                    inSection = line.contains("{{langue|\(language)}}")
                }
                if !definitions.isEmpty { firstDefinitionBlock.append("") }
                continue
            }
            guard inSection else { continue }
            if line.hasPrefix("#"), let next = line.dropFirst().first, !"*:#".contains(next) {
                let cleaned = clean(String(line.dropFirst()), language: language)
                if !cleaned.isEmpty { definitions.append(cleaned) }
            } else if definitions.count == 1 {
                firstDefinitionBlock.append(line)
            }
        }
        return (definitions, shortestExample(in: firstDefinitionBlock.joined(separator: "\n"), language: language))
    }

    private static func shortestExample(in block: String, language: String) -> String? {
        var examples: [String] = []
        for template in templates(named: "exemple", in: block) {
            let args = splitTopLevel(template).dropFirst()
            let positional = args.filter { !$0.contains(#/^\s*[\w-]+\s*=/#) }
            let sens = args.first { $0.contains(#/^\s*sens\s*=/#) }?
                .split(separator: "=", maxSplits: 1).last.map(String.init)
            guard let raw = positional.first else { continue }
            let text = clean(raw, language: language)
            guard !text.isEmpty else { continue }
            let translation = sens.map { clean($0, language: language) } ?? ""
            examples.append(translation.isEmpty ? text : "\(text) — \(translation)")
        }
        for line in block.split(separator: "\n") where line.hasPrefix("#*") && !line.hasPrefix("#*:") && !line.contains("{{exemple") {
            let text = clean(String(line.dropFirst(2)).replacing(#/\{\{source\|.*\}\}/#, with: ""), language: language)
            if !text.isEmpty { examples.append(text) }
        }
        return examples.min { $0.count < $1.count }
    }

    private static func templates(named name: String, in text: String) -> [String] {
        var results: [String] = []
        var searchStart = text.startIndex
        while let open = text.range(of: "{{\(name)", range: searchStart..<text.endIndex) {
            var depth = 0
            var index = open.lowerBound
            var end: String.Index?
            while index < text.endIndex {
                let rest = text[index...]
                if rest.hasPrefix("{{") {
                    depth += 1
                    index = text.index(index, offsetBy: 2)
                } else if rest.hasPrefix("}}") {
                    depth -= 1
                    index = text.index(index, offsetBy: 2)
                    if depth == 0 { end = index; break }
                } else {
                    index = text.index(after: index)
                }
            }
            guard let end else { break }
            results.append(String(text[text.index(open.lowerBound, offsetBy: 2)..<text.index(end, offsetBy: -2)]))
            searchStart = end
        }
        return results
    }

    private static func splitTopLevel(_ text: String) -> [String] {
        var parts: [String] = []
        var current = ""
        var depth = 0
        var index = text.startIndex
        while index < text.endIndex {
            let rest = text[index...]
            if rest.hasPrefix("{{") || rest.hasPrefix("[[") {
                depth += 1
                current += rest.prefix(2)
                index = text.index(index, offsetBy: 2)
            } else if rest.hasPrefix("}}") || rest.hasPrefix("]]") {
                depth -= 1
                current += rest.prefix(2)
                index = text.index(index, offsetBy: 2)
            } else {
                if text[index] == "|" && depth == 0 {
                    parts.append(current)
                    current = ""
                } else {
                    current.append(text[index])
                }
                index = text.index(after: index)
            }
        }
        parts.append(current)
        return parts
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
