import Foundation

@MainActor
enum RandomWords {
    private static let maxSeen = 300
    private static var pools: [Language: [(level: Int, word: String)]] = [:]

    private static func pool(for language: Language, level: Int) -> [String] {
        let entries = pools[language] ?? {
            let url = Bundle.main.url(forResource: "random_\(language.rawValue)", withExtension: "txt")
            let lines = url.flatMap { try? String(contentsOf: $0, encoding: .utf8) }?.split(separator: "\n") ?? []
            let entries = lines.compactMap { line -> (level: Int, word: String)? in
                let parts = line.split(separator: "\t")
                guard parts.count == 2, let level = Int(parts[0]) else { return nil }
                return (level, String(parts[1]))
            }
            pools[language] = entries
            return entries
        }()
        return entries.filter { $0.level == level }.map(\.word)
    }

    private static func seenKey(_ language: Language) -> String { "seenRandom_\(language.rawValue)" }

    private static func seen(_ language: Language) -> [String] {
        UserDefaults.standard.stringArray(forKey: seenKey(language)) ?? []
    }

    static func markSeen(_ word: String, language: Language) {
        let updated = (seen(language) + [word]).suffix(maxSeen)
        UserDefaults.standard.set(Array(updated), forKey: seenKey(language))
    }

    static func next(language: Language, level: Int, excluding: Set<String> = []) -> String? {
        let own = Set(Store.activeWords().map { $0.text.lowercased() } + Store.masteredWords().map { $0.text.lowercased() })
        let available = pool(for: language, level: level).filter { !own.contains($0) && !excluding.contains($0) }
        let seen = Set(seen(language))
        return available.filter { !seen.contains($0) }.randomElement() ?? available.randomElement()
    }

    static func fetch(language: Language, level: Int, excluding: Set<String> = []) async -> Word? {
        var tried = excluding
        for _ in 0..<5 {
            guard let text = next(language: language, level: level, excluding: tried) else { return nil }
            tried.insert(text)
            markSeen(text, language: language)
            guard let lookup = await DefinitionService.lookup(text, language: language) else { continue }
            let word = Word(text: text, language: language)
            word.definition = lookup.definition
            word.example = lookup.example ?? ""
            word.lookupDone = true
            return word
        }
        return nil
    }
}
