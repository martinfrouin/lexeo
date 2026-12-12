import Foundation
import FoundationModels

struct Evaluation {
    let grade: Grade
    let explanation: String
}

@Generable
private struct ModelEvaluation {
    @Guide(description: "Une phrase courte en français, qui s'adresse à l'utilisateur (tu), expliquant ce qui est juste ou ce qui manque")
    var explanation: String
    @Guide(description: "juste, partiel ou faux")
    var verdict: ModelVerdict
}

@Generable
private enum ModelVerdict {
    case juste, partiel, faux

    var grade: Grade {
        switch self {
        case .juste: .correct
        case .partiel: .partial
        case .faux: .wrong
        }
    }
}

enum Grader {
    static var isAvailable: Bool { SystemLanguageModel.default.isAvailable }

    private static let instructions = """
    Tu vérifies si une personne connaît le sens d'un mot. Compare sa réponse à la définition de référence.
    Sois tolérant : une paraphrase, un synonyme ou une explication avec ses propres mots qui garde le sens est « juste ».
    « partiel » : réponse vague, incomplète, ou seulement en partie correcte.
    « faux » : sens différent, contresens, ou réponse vide.
    N'exige jamais la formulation exacte et ignore les fautes d'orthographe.
    Pour un mot anglais, une traduction française correcte est « juste ».
    Si la définition de référence est vide, juge d'après le sens usuel du mot.
    """

    static func evaluate(word: Word, answer: String) async throws -> Evaluation {
        let session = LanguageModelSession(instructions: instructions)
        let prompt = """
        Mot (\(word.language == .fr ? "français" : "anglais")) : \(word.text)
        Définition de référence : \(word.definition)
        Réponse de la personne : \(answer)
        """
        let response = try await session.respond(to: prompt, generating: ModelEvaluation.self)
        return Evaluation(grade: response.content.verdict.grade, explanation: response.content.explanation)
    }
}
