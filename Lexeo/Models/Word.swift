import Foundation
import SwiftData
import FSRS

enum Language: String, CaseIterable, Identifiable {
    case fr, en

    var id: String { rawValue }
    var code: String { rawValue.uppercased() }
    var locale: Locale { Locale(identifier: self == .fr ? "fr-FR" : "en-US") }
}

enum Grade: String, CaseIterable {
    case correct, partial, wrong

    var rating: Rating {
        switch self {
        case .correct: .good
        case .partial: .hard
        case .wrong: .again
        }
    }

    var label: String {
        switch self {
        case .correct: "Juste"
        case .partial: "Partiel"
        case .wrong: "Faux"
        }
    }

    var emoji: String {
        switch self {
        case .correct: "✅"
        case .partial: "🟠"
        case .wrong: "❌"
        }
    }
}

@Model
final class Word {
    var id: UUID
    var text: String
    var definition: String
    var example: String = ""
    var languageRaw: String
    var createdAt: Date
    var due: Date
    var mastered: Bool
    var lookupDone: Bool
    var pendingAnswer: String?
    var cardData: Data
    @Relationship(deleteRule: .cascade, inverse: \ReviewEntry.word)
    var reviews: [ReviewEntry] = []

    init(text: String, language: Language, now: Date = .now) {
        let firstDue = Calendar.current.startOfDay(for: now.addingTimeInterval(86_400))
        var card = FSRSDefaults().createEmptyCard(now: now)
        card.due = firstDue
        id = UUID()
        self.text = text
        definition = ""
        languageRaw = language.rawValue
        createdAt = now
        due = firstDue
        mastered = false
        lookupDone = false
        cardData = (try? JSONEncoder().encode(card)) ?? Data()
    }

    var language: Language {
        get { Language(rawValue: languageRaw) ?? .fr }
        set { languageRaw = newValue.rawValue }
    }

    var card: Card {
        get { (try? JSONDecoder().decode(Card.self, from: cardData)) ?? FSRSDefaults().createEmptyCard() }
        set {
            cardData = (try? JSONEncoder().encode(newValue)) ?? cardData
            due = newValue.due
        }
    }
}

@Model
final class ReviewEntry {
    var date: Date
    var answer: String?
    var explanation: String?
    var nextDue: Date?
    var gradeRaw: String
    var logData: Data
    var word: Word?

    init(date: Date, answer: String?, explanation: String?, nextDue: Date, grade: Grade, log: ReviewLog) {
        self.date = date
        self.answer = answer
        self.explanation = explanation
        self.nextDue = nextDue
        gradeRaw = grade.rawValue
        logData = (try? JSONEncoder().encode(log)) ?? Data()
    }

    var grade: Grade { Grade(rawValue: gradeRaw) ?? .wrong }
}

@Model
final class PracticeSession {
    var date: Date
    var languageRaw: String
    var level: Int
    var length: Int
    var score: Double
    @Relationship(deleteRule: .cascade, inverse: \PracticeResult.session)
    var results: [PracticeResult] = []

    init(date: Date = .now, language: Language, level: Int, length: Int, score: Double) {
        self.date = date
        languageRaw = language.rawValue
        self.level = level
        self.length = length
        self.score = score
    }

    var language: Language { Language(rawValue: languageRaw) ?? .fr }
    var orderedResults: [PracticeResult] { results.sorted { $0.order < $1.order } }

    static func streak(_ sessions: [PracticeSession], now: Date = .now) -> Int {
        let calendar = Calendar.current
        let days = Set(sessions.map { calendar.startOfDay(for: $0.date) })
        var day = calendar.startOfDay(for: now)
        if !days.contains(day) { day = calendar.date(byAdding: .day, value: -1, to: day)! }
        var count = 0
        while days.contains(day) {
            count += 1
            day = calendar.date(byAdding: .day, value: -1, to: day)!
        }
        return count
    }
}

@Model
final class PracticeResult {
    var order: Int
    var text: String
    var definition: String
    var example: String
    var gradeRaw: String?
    var session: PracticeSession?

    init(order: Int, word: Word, grade: Grade?) {
        self.order = order
        text = word.text
        definition = word.definition
        example = word.example
        gradeRaw = grade?.rawValue
    }

    var grade: Grade? { gradeRaw.flatMap { Grade(rawValue: $0) } }
}
