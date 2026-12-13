import SwiftUI

struct ReviewView: View {
    let firstWordID: UUID?

    private enum Phase {
        case answering
        case grading
        case result(Grade, explanation: String?)
        case selfGrading
    }

    @Environment(\.dismiss) private var dismiss
    @State private var queue: [Word] = []
    @State private var answer = ""
    @State private var phase = Phase.answering
    @State private var reviewed = 0
    @State private var speech = SpeechRecognizer()
    @FocusState private var answerFocused: Bool

    private var word: Word? { queue.first }

    var body: some View {
        NavigationStack {
            Group {
                if let word {
                    card(for: word)
                } else {
                    ContentUnavailableView(
                        "C'est tout pour aujourd'hui",
                        systemImage: "party.popper",
                        description: Text(reviewed > 0 ? "\(reviewed) mot\(reviewed > 1 ? "s" : "") révisé\(reviewed > 1 ? "s" : "")." : "Aucun mot à réviser.")
                    )
                }
            }
            .padding()
            .toolbar {
                Button("Fermer", systemImage: "xmark") { dismiss() }
            }
        }
        .onAppear(perform: loadQueue)
        .onDisappear { speech.stop() }
    }

    private func card(for word: Word) -> some View {
        VStack(alignment: .leading, spacing: 20) {
            HStack(alignment: .firstTextBaseline) {
                Text(word.text).font(.largeTitle.bold())
                Text(word.language.code).font(.caption).foregroundStyle(.secondary)
                Spacer()
                Text("\(queue.count)").font(.caption).foregroundStyle(.secondary)
            }

            switch phase {
            case .answering, .grading:
                answerInput(isGrading: { if case .grading = phase { true } else { false } }())
            case let .result(grade, explanation):
                result(grade: grade, explanation: explanation, word: word)
            case .selfGrading:
                selfGrading(word: word)
            }
            Spacer()
        }
    }

    private func answerInput(isGrading: Bool) -> some View {
        VStack(spacing: 16) {
            HStack(alignment: .top) {
                TextField("Ta définition…", text: $answer, axis: .vertical)
                    .lineLimit(3...8)
                    .focused($answerFocused)
                    .textFieldStyle(.roundedBorder)
                Button {
                    toggleDictation()
                } label: {
                    Image(systemName: speech.isRecording ? "stop.circle.fill" : "mic.circle.fill")
                        .font(.system(size: 36))
                        .foregroundStyle(speech.isRecording ? .red : .accentColor)
                }
            }
            if isGrading {
                ProgressView("Vérification…")
            } else {
                HStack {
                    Button("Je ne sais pas") { phase = .result(.wrong, explanation: nil) }
                        .buttonStyle(.bordered)
                    Spacer()
                    Button("Valider", action: submit)
                        .buttonStyle(.borderedProminent)
                        .disabled(answer.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
        }
        .disabled(isGrading)
        .onAppear { answerFocused = true }
    }

    private func result(grade: Grade, explanation: String?, word: Word) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("\(grade.emoji) \(grade.label)").font(.title2.bold())
            if let explanation { Text(explanation) }
            definition(of: word)
            HStack {
                Menu("Je conteste") {
                    ForEach(Grade.allCases.filter { $0 != grade }, id: \.self) { other in
                        Button("\(other.emoji) C'était \(other.label.lowercased())") {
                            phase = .result(other, explanation: "Corrigé par toi.")
                        }
                    }
                }
                Spacer()
                Button("Suivant") { finish(with: grade) }
                    .buttonStyle(.borderedProminent)
            }
        }
    }

    private func selfGrading(word: Word) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            definition(of: word)
            Text("Ta réponse était…").font(.headline)
            HStack {
                ForEach(Grade.allCases, id: \.self) { grade in
                    Button("\(grade.emoji) \(grade.label)") { finish(with: grade) }
                        .buttonStyle(.bordered)
                }
            }
        }
    }

    private func definition(of word: Word) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Définition").font(.caption).foregroundStyle(.secondary)
            Text(word.definition.isEmpty ? "Aucune définition enregistrée." : word.definition)
            if !word.example.isEmpty {
                Text(word.example).italic().foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding()
        .background(.quaternary, in: .rect(cornerRadius: 12))
    }

    private func loadQueue() {
        var words = Store.activeWords().filter { $0.due <= .now || $0.pendingAnswer != nil }
        words.sort { ($0.pendingAnswer != nil ? 0 : 1) < ($1.pendingAnswer != nil ? 0 : 1) }
        if let firstWordID, let first = Store.word(id: firstWordID), !first.mastered {
            words.removeAll { $0.id == firstWordID }
            words.insert(first, at: 0)
        }
        queue = words
        prepare()
    }

    private func prepare() {
        answer = queue.first?.pendingAnswer ?? ""
        phase = .answering
    }

    private func toggleDictation() {
        if speech.isRecording {
            speech.stop()
            return
        }
        guard let word else { return }
        let prefix = answer.isEmpty ? "" : answer + " "
        Task { await speech.start(locale: word.language.locale) { answer = prefix + $0 } }
    }

    private func submit() {
        speech.stop()
        guard let word else { return }
        guard Grader.isAvailable else {
            phase = .selfGrading
            return
        }
        phase = .grading
        Task {
            do {
                let evaluation = try await Grader.evaluate(word: word, answer: answer)
                phase = .result(evaluation.grade, explanation: evaluation.explanation)
            } catch {
                phase = .selfGrading
            }
        }
    }

    private func finish(with grade: Grade) {
        guard let word else { return }
        let trimmed = answer.trimmingCharacters(in: .whitespacesAndNewlines)
        var explanation: String?
        if case let .result(_, text) = phase { explanation = text }
        Scheduler.record(grade, answer: trimmed.isEmpty ? nil : trimmed, explanation: explanation, for: word)
        reviewed += 1
        queue.removeFirst()
        prepare()
    }
}
