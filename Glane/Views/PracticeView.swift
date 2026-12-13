import SwiftUI

struct PracticeView: View {
    private enum Phase {
        case loading
        case unavailable
        case answering
        case grading
        case result(Grade?, explanation: String?)
    }

    @Environment(\.dismiss) private var dismiss
    @AppStorage("language") private var language: Language = .fr
    @State private var word: Word?
    @State private var upcoming: Task<Word?, Never>?
    @State private var phase = Phase.loading
    @State private var answer = ""
    @State private var added = false
    @State private var speech = SpeechRecognizer()
    @FocusState private var answerFocused: Bool

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 20) {
                Picker("Langue", selection: $language) {
                    ForEach(Language.allCases) { Text($0.code).tag($0) }
                }
                .pickerStyle(.segmented)

                content
                Spacer()
            }
            .padding()
            .navigationTitle("S'entraîner")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                Button("Fermer", systemImage: "xmark") { dismiss() }
            }
        }
        .task { await loadNext(reset: true) }
        .onChange(of: language) { Task { await loadNext(reset: true) } }
        .onDisappear { speech.stop() }
    }

    @ViewBuilder
    private var content: some View {
        switch phase {
        case .loading:
            ProgressView().frame(maxWidth: .infinity)
        case .unavailable:
            ContentUnavailableView {
                Label("Pas de mot disponible", systemImage: "wifi.slash")
            } description: {
                Text("Vérifie ta connexion : la définition vient du Wiktionnaire.")
            } actions: {
                Button("Réessayer") { Task { await loadNext(reset: true) } }
            }
        case .answering, .grading:
            if let word { question(for: word) }
        case let .result(grade, explanation):
            if let word { result(for: word, grade: grade, explanation: explanation) }
        }
    }

    private func title(for word: Word) -> some View {
        Text(word.text).font(.largeTitle.bold())
    }

    private func question(for word: Word) -> some View {
        let isGrading = if case .grading = phase { true } else { false }
        return VStack(alignment: .leading, spacing: 16) {
            title(for: word)
            Text(word.language == .fr ? "Que veut dire ce mot ?" : "Comment le traduire ?")
                .foregroundStyle(.secondary)
            HStack(alignment: .top) {
                TextField(word.language == .fr ? "Ta définition…" : "Ta traduction…", text: $answer, axis: .vertical)
                    .lineLimit(3...8)
                    .focused($answerFocused)
                    .textFieldStyle(.roundedBorder)
                Button {
                    toggleDictation(for: word)
                } label: {
                    Image(systemName: speech.isRecording ? "stop.circle.fill" : "mic.circle.fill")
                        .font(.system(size: 36))
                        .foregroundStyle(speech.isRecording ? .red : .accentColor)
                }
            }
            if isGrading {
                ProgressView("Vérification…").frame(maxWidth: .infinity)
            } else {
                HStack {
                    Button("Je ne sais pas") { phase = .result(.wrong, explanation: nil) }
                        .buttonStyle(.bordered)
                    Spacer()
                    Button("Valider") { submit(word) }
                        .buttonStyle(.borderedProminent)
                        .disabled(answer.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
        }
        .disabled(isGrading)
    }

    private func result(for word: Word, grade: Grade?, explanation: String?) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            title(for: word)
            if let grade { Text("\(grade.emoji) \(grade.label)").font(.title2.bold()) }
            if let explanation { Text(explanation) }
            VStack(alignment: .leading, spacing: 6) {
                Text(word.definition)
                if !word.example.isEmpty {
                    Text(word.example).italic().foregroundStyle(.secondary)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding()
            .background(.quaternary, in: .rect(cornerRadius: 12))
            HStack {
                Button(added ? "Ajouté" : "Ajouter à mes mots", systemImage: added ? "checkmark" : "plus") {
                    Store.add(word)
                    added = true
                }
                .buttonStyle(.bordered)
                .disabled(added)
                Spacer()
                Button("Suivant") { Task { await loadNext(reset: false) } }
                    .buttonStyle(.borderedProminent)
            }
        }
    }

    private func loadNext(reset: Bool) async {
        speech.stop()
        answer = ""
        added = false
        phase = .loading
        if reset {
            upcoming?.cancel()
            upcoming = nil
        }
        let current = language
        let next: Word?
        if let upcoming {
            next = await upcoming.value
        } else {
            next = await RandomWords.fetch(language: current)
        }
        guard current == language else { return }
        word = next
        phase = next == nil ? .unavailable : .answering
        if next != nil { answerFocused = true }
        let excluded: Set<String> = next.map { [$0.text] } ?? []
        upcoming = Task { await RandomWords.fetch(language: current, excluding: excluded) }
    }

    private func toggleDictation(for word: Word) {
        if speech.isRecording {
            speech.stop()
            return
        }
        let prefix = answer.isEmpty ? "" : answer + " "
        Task { await speech.start(locale: word.language.locale) { answer = prefix + $0 } }
    }

    private func submit(_ word: Word) {
        speech.stop()
        guard Grader.isAvailable else {
            phase = .result(nil, explanation: nil)
            return
        }
        phase = .grading
        Task {
            let evaluation = try? await Grader.evaluate(word: word, answer: answer)
            phase = .result(evaluation?.grade, explanation: evaluation?.explanation)
        }
    }
}
