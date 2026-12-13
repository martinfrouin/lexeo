import Foundation
import FSRS

@MainActor
enum Scheduler {
    static let fsrs = FSRS(parameters: FSRSParameters(w: FSRSDefaults.defaultWv6, enableShortTerm: false))
    static let masteryStabilityDays = 180.0

    static func record(_ grade: Grade, answer: String?, explanation: String? = nil, for word: Word, now: Date = .now) {
        guard let result = try? fsrs.next(card: word.card, now: now, grade: grade.rating) else { return }
        word.card = result.card
        word.mastered = grade != .wrong && result.card.stability >= masteryStabilityDays
        word.pendingAnswer = nil
        let entry = ReviewEntry(date: now, answer: answer, explanation: explanation, nextDue: result.card.due, grade: grade, log: result.log)
        Store.context.insert(entry)
        entry.word = word
        try? Store.context.save()
        NotificationService.reschedule()
    }
}
