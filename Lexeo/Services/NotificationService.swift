import Foundation
import UserNotifications

@MainActor
enum NotificationService {
    static let reviewCategory = "REVIEW"
    static let answerAction = "ANSWER"
    private static let wordKey = "wordID"
    private static let daysAhead = 30
    private static var center: UNUserNotificationCenter { .current() }

    static var isEnabled: Bool {
        UserDefaults.standard.object(forKey: "notificationsEnabled") as? Bool ?? true
    }

    static var reminderTime: DateComponents {
        let defaults = UserDefaults.standard
        let hour = defaults.object(forKey: "reminderHour") as? Int ?? 9
        let minute = defaults.object(forKey: "reminderMinute") as? Int ?? 0
        return DateComponents(hour: hour, minute: minute)
    }

    static func registerCategories() {
        let answer = UNTextInputNotificationAction(
            identifier: answerAction,
            title: "Répondre",
            options: [],
            textInputButtonTitle: "Valider",
            textInputPlaceholder: "Ta définition…"
        )
        let category = UNNotificationCategory(identifier: reviewCategory, actions: [answer], intentIdentifiers: [])
        center.setNotificationCategories([category])
    }

    static func requestAuthorization() async {
        _ = try? await center.requestAuthorization(options: [.alert, .sound, .badge])
    }

    static func reschedule(now: Date = .now) {
        center.removeAllPendingNotificationRequests()
        let words = Store.activeWords()
        try? center.setBadgeCount(words.filter { $0.due <= now }.count)
        guard isEnabled else { return }

        let calendar = Calendar.current
        let time = reminderTime
        for offset in 0..<daysAhead {
            guard let day = calendar.date(byAdding: .day, value: offset, to: now),
                  let slot = calendar.date(bySettingHour: time.hour ?? 9, minute: time.minute ?? 0, second: 0, of: day),
                  slot > now
            else { continue }
            let due = words.filter { $0.due <= slot }
            guard let word = due.first else { continue }
            let trigger = UNCalendarNotificationTrigger(
                dateMatching: calendar.dateComponents([.year, .month, .day, .hour, .minute], from: slot),
                repeats: false
            )
            let body = due.count > 1 ? "Appuie longuement pour répondre · \(due.count) mots à réviser" : "Appuie longuement pour répondre"
            center.add(UNNotificationRequest(identifier: "review-\(offset)", content: question(for: word, body: body), trigger: trigger))
        }
        schedulePracticeReminder(now: now)
    }

    private static func schedulePracticeReminder(now: Date) {
        let sessions = Store.practiceSessions()
        guard let last = sessions.first,
              let slot = Calendar.current.date(byAdding: .day, value: 1, to: last.date),
              slot > now
        else { return }
        let streak = PracticeSession.streak(sessions, now: last.date)
        let content = UNMutableNotificationContent()
        content.title = "Un petit entraînement ?"
        content.body = streak > 1
            ? "🔥 \(streak) jours d'affilée, entraîne-toi aujourd'hui pour garder ta série."
            : "Quelques mots au hasard pour continuer sur ta lancée."
        content.sound = .default
        let trigger = UNCalendarNotificationTrigger(
            dateMatching: Calendar.current.dateComponents([.year, .month, .day, .hour, .minute], from: slot),
            repeats: false
        )
        center.add(UNNotificationRequest(identifier: "practice", content: content, trigger: trigger))
    }

    private static func prompt(for word: Word) -> String {
        switch word.language {
        case .fr: "Que veut dire « \(word.text) » ?"
        case .en: "Comment traduire « \(word.text) » ?"
        }
    }

    private static func question(for word: Word, body: String) -> UNMutableNotificationContent {
        let content = UNMutableNotificationContent()
        content.title = prompt(for: word)
        content.body = body
        content.sound = .default
        content.categoryIdentifier = reviewCategory
        content.userInfo = [wordKey: word.id.uuidString]
        return content
    }

    static func handle(_ response: UNNotificationResponse) async {
        guard let raw = response.notification.request.content.userInfo[wordKey] as? String,
              let id = UUID(uuidString: raw),
              let word = Store.word(id: id)
        else { return }

        if response.actionIdentifier == answerAction,
           let text = (response as? UNTextInputNotificationResponse)?.userText {
            await answer(text, for: word)
        } else {
            Router.shared.reviewWordID = word.id
        }
    }

    private static func answer(_ text: String, for word: Word) async {
        do {
            let evaluation = try await Grader.evaluate(word: word, answer: text)
            Scheduler.record(evaluation.grade, answer: text, explanation: evaluation.explanation, for: word)
            postResult(evaluation, for: word)
        } catch {
            word.pendingAnswer = text
            try? Store.context.save()
            let content = UNMutableNotificationContent()
            content.title = "Réponse enregistrée"
            content.body = "Touche pour voir le verdict sur « \(word.text) »."
            content.userInfo = [wordKey: word.id.uuidString]
            try? await center.add(UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: nil))
        }
    }

    private static func postResult(_ evaluation: Evaluation, for word: Word) {
        let next = Store.dueWords().first { $0.id != word.id }
        let content = next.map { question(for: $0, body: "") } ?? UNMutableNotificationContent()
        content.title = "\(evaluation.grade.emoji) \(evaluation.grade.label) · \(word.text)"
        var lines = [evaluation.explanation]
        if !word.definition.isEmpty { lines.append(word.definition) }
        if let next { lines.append("Suivant : \(prompt(for: next))") }
        content.body = lines.joined(separator: "\n")
        content.sound = .default
        center.add(UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: nil))
    }
}
