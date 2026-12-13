import Foundation
import FoundationModels

struct Evaluation {
    let grade: Grade
    let explanation: String
}

@Generable
private struct ModelEvaluation {
    @Guide(description: "Le sens principal du mot d'après la définition, en quelques mots")
    var referenceMeaning: String
    @Guide(description: "Ce que veut dire la réponse de la personne, en quelques mots")
    var answerMeaning: String
    @Guide(description: "Vrai si la réponse exprime la même idée qu'un des sens de la définition. Faux si elle exprime une autre idée, même voisine ou compatible : « bizarre » n'est pas « qui parle peu »")
    var sameMeaning: Bool
    @Guide(description: "Faux si la réponse est si générale qu'elle pourrait définir beaucoup d'autres mots, comme « un sentiment », « un défaut » ou « quelque chose de négatif ». Vrai sinon")
    var precise: Bool
    @Guide(description: "Une phrase courte en français, qui s'adresse à l'utilisateur (tu), expliquant le verdict")
    var explanation: String

    var grade: Grade {
        guard sameMeaning else { return .wrong }
        return precise ? .correct : .partial
    }
}

enum Grader {
    static var isAvailable: Bool { SystemLanguageModel.default.isAvailable }

    private static let instructions = """
    Tu vérifies si une personne connaît le sens d'un mot, en comparant sa réponse à la définition de référence.
    Connaître un seul des sens suffit. Une paraphrase, un synonyme proche, ou décrire la personne plutôt que la qualité garde le même sens.
    Pour un mot anglais, la réponse est une traduction française.
    Ignore l'orthographe et la formulation.
    Si la définition de référence est vide, juge d'après le sens usuel du mot.
    """

    static func evaluate(word: Word, answer: String) async throws -> Evaluation {
        let session = LanguageModelSession(instructions: instructions)
        let prompt = """
        Mot (\(word.language == .fr ? "français" : "anglais")) : \(word.text)
        Définition de référence : \(word.definition)
        Réponse de la personne : \(answer)
        """
        let response = try await session.respond(to: prompt, generating: ModelEvaluation.self, options: GenerationOptions(sampling: .greedy))
        return Evaluation(grade: response.content.grade, explanation: response.content.explanation)
    }
}
