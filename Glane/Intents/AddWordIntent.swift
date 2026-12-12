import AppIntents

struct AddWordIntent: AppIntent {
    static let title: LocalizedStringResource = "Ajouter un mot"
    static let description = IntentDescription("Ajoute un mot à apprendre dans Glane.")

    @Parameter(title: "Mot", requestValueDialog: "Quel mot ?")
    var word: String

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        guard let added = await Store.addWord(word, language: Store.defaultLanguage) else {
            return .result(dialog: "Je n'ai pas compris le mot.")
        }
        guard let first = added.definition.split(separator: "\n").first else {
            return .result(dialog: "« \(added.text) » ajouté. Pas de définition trouvée, tu pourras l'écrire dans l'app.")
        }
        return .result(dialog: "« \(added.text) » ajouté : \(String(first))")
    }
}

struct GlaneShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: AddWordIntent(),
            phrases: [
                "Ajoute un mot à \(.applicationName)",
                "Ajoute un mot dans \(.applicationName)",
                "Nouveau mot dans \(.applicationName)",
            ],
            shortTitle: "Ajouter un mot",
            systemImageName: "plus.circle"
        )
    }
}
