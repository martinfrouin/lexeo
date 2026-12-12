import Foundation
import SwiftData

@MainActor
enum Store {
    static let container: ModelContainer = {
        do {
            return try ModelContainer(for: Word.self, ReviewEntry.self)
        } catch {
            fatalError("Unable to open the store: \(error)")
        }
    }()

    static var context: ModelContext { container.mainContext }

    static var defaultLanguage: Language {
        Language(rawValue: UserDefaults.standard.string(forKey: "language") ?? "") ?? .fr
    }

    @discardableResult
    static func addWord(_ raw: String, language: Language) async -> Word? {
        let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return nil }
        let word = Word(text: text, language: language)
        context.insert(word)
        try? context.save()
        NotificationService.reschedule()
        await fetchDefinition(for: word)
        return word
    }

    static func fetchDefinition(for word: Word) async {
        word.lookupDone = false
        let definition = await DefinitionService.lookup(word.text, language: word.language)
        if let definition { word.definition = definition }
        word.lookupDone = true
        try? context.save()
    }

    static func word(id: UUID) -> Word? {
        try? context.fetch(FetchDescriptor<Word>(predicate: #Predicate { $0.id == id })).first
    }

    static func activeWords() -> [Word] {
        let descriptor = FetchDescriptor<Word>(
            predicate: #Predicate { !$0.mastered },
            sortBy: [SortDescriptor(\.due)]
        )
        return (try? context.fetch(descriptor)) ?? []
    }

    static func dueWords(now: Date = .now) -> [Word] {
        activeWords().filter { $0.due <= now }
    }
}
