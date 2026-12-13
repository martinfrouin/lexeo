import SwiftData
import SwiftUI

struct PracticeView: View {
    private enum Phase {
        case setup
        case loading
        case unavailable
        case answering
        case grading
        case result(Grade?, explanation: String?)
        case summary(PracticeSession)
    }

    @Environment(\.dismiss) private var dismiss
    @Query(sort: \PracticeSession.date, order: .reverse) private var sessions: [PracticeSession]
    @AppStorage("language") private var language: Language = .fr
    @AppStorage("randomLevel_fr") private var frLevel = 1
    @AppStorage("randomLevel_en") private var enLevel = 1
    @AppStorage("practiceLength") private var length = 10
    @State private var word: Word?
    @State private var upcoming: Task<Word?, Never>?
    @State private var phase = Phase.setup
    @State private var answer = ""
    @State private var results: [(word: Word, grade: Grade?)] = []
    @State private var addedIDs: Set<UUID> = []
    @State private var speech = SpeechRecognizer()
    @FocusState private var answerFocused: Bool

    var body: some View {
        NavigationStack {
            Group {
                switch phase {
                case .setup:
                    setup
                case let .summary(session):
                    summary(session)
                default:
                    VStack(alignment: .leading, spacing: 20) {
                        progress
                        content
                        Spacer()
                    }
                    .padding()
                }
            }
            .navigationTitle("S'entraîner")
            .navigationBarTitleDisplayMode(.inline)
            .navigationDestination(for: PracticeSession.self) { PracticeSessionView(session: $0) }
            .toolbar {
                Button("Fermer", systemImage: "xmark") { close() }
            }
        }
        .onDisappear {
            speech.stop()
            upcoming?.cancel()
        }
    }

    private var level: Int { language == .fr ? frLevel : enLevel }
    private var score: Double { results.reduce(0) { $0 + ($1.grade?.points ?? 0) } }
    private var streak: Int { PracticeSession.streak(sessions) }

    private var isRunning: Bool {
        switch phase {
        case .setup, .summary: false
        default: true
        }
    }

    private var setup: some View {
        let best = sessions
            .filter { $0.language == language && $0.level == level && $0.length == length && length > 0 }
            .map(\.score)
            .max()
        return List {
            Section {
                Picker("Langue", selection: $language) {
                    ForEach(Language.allCases) { Text($0.code).tag($0) }
                }
                Picker("Niveau", selection: language == .fr ? $frLevel : $enLevel) {
                    ForEach(1...3, id: \.self) { Text(levelName($0)).tag($0) }
                }
                Picker("Série", selection: $length) {
                    Text("10 mots").tag(10)
                    Text("20 mots").tag(20)
                    Text("Illimité").tag(0)
                }
            }
            .pickerStyle(.segmented)

            Section {
                Button("Commencer") { start() }
                    .font(.headline)
                    .frame(maxWidth: .infinity)
            } footer: {
                VStack(alignment: .leading, spacing: 4) {
                    if streak > 0 { Text("🔥 \(streak) jour\(streak > 1 ? "s" : "") d'affilée") }
                    if let best { Text("Meilleur score : \(best.formatted())/\(length)") }
                }
            }

            if !sessions.isEmpty {
                Section("Historique") {
                    ForEach(sessions.prefix(30)) { session in
                        NavigationLink(value: session) { SessionRow(session: session) }
                    }
                }
            }
        }
    }

    private var progress: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(length > 0 ? "\(results.count)/\(length)" : "\(results.count) mot\(results.count > 1 ? "s" : "")")
                Text("·")
                Text("\(score.formatted()) pt\(score > 1 ? "s" : "")")
                Spacer()
                if length == 0 {
                    Button("Terminer") { finish() }
                        .disabled(results.isEmpty)
                }
            }
            .font(.subheadline.monospacedDigit())
            .foregroundStyle(.secondary)
            if length > 0 {
                ProgressView(value: Double(results.count), total: Double(length))
            }
        }
    }

    @ViewBuilder
    private var content: some View {
        switch phase {
        case .setup, .summary:
            EmptyView()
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
                    Button("Je ne sais pas") { record(.wrong, explanation: nil, for: word) }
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
        let added = addedIDs.contains(word.id)
        let isLast = length > 0 && results.count >= length
        return VStack(alignment: .leading, spacing: 16) {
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
                    add(word)
                }
                .buttonStyle(.bordered)
                .disabled(added)
                Spacer()
                Button(isLast ? "Voir le résultat" : "Suivant") {
                    if isLast { finish() } else { Task { await loadNext(reset: false) } }
                }
                .buttonStyle(.borderedProminent)
            }
        }
    }

    private func summary(_ session: PracticeSession) -> some View {
        let missed = results.filter { $0.grade != .correct && !addedIDs.contains($0.word.id) }
        return List {
            Section {
                VStack(spacing: 6) {
                    Text("\(session.score.formatted())/\(session.results.count)")
                        .font(.system(size: 56, weight: .bold).monospacedDigit())
                    if streak > 0 {
                        Text("🔥 \(streak) jour\(streak > 1 ? "s" : "") d'affilée").foregroundStyle(.secondary)
                    }
                }
                .frame(maxWidth: .infinity)
            }
            Section {
                Button("Ajouter les mots ratés (\(missed.count))", systemImage: "plus") {
                    missed.forEach { add($0.word) }
                }
                .disabled(missed.isEmpty)
                Button("Rejouer", systemImage: "arrow.clockwise") { start() }
            }
            Section("Mots") {
                PracticeResultRows(results: session.orderedResults)
            }
        }
    }

    private func start() {
        results = []
        addedIDs = []
        Task { await loadNext(reset: true) }
    }

    private func finish() {
        speech.stop()
        upcoming?.cancel()
        upcoming = nil
        let session = PracticeSession(language: language, level: level, length: length, score: score)
        session.results = results.enumerated().map { PracticeResult(order: $0.offset, word: $0.element.word, grade: $0.element.grade) }
        Store.savePractice(session)
        phase = .summary(session)
    }

    private func close() {
        if isRunning, length == 0, !results.isEmpty { finish() }
        dismiss()
    }

    private func add(_ word: Word) {
        Store.add(word)
        addedIDs.insert(word.id)
    }

    private func record(_ grade: Grade?, explanation: String?, for word: Word) {
        results.append((word, grade))
        phase = .result(grade, explanation: explanation)
    }

    private func loadNext(reset: Bool) async {
        speech.stop()
        answer = ""
        phase = .loading
        if reset {
            upcoming?.cancel()
            upcoming = nil
        }
        let current = language
        let currentLevel = level
        let next: Word?
        if let upcoming {
            next = await upcoming.value
        } else {
            next = await RandomWords.fetch(language: current, level: currentLevel)
        }
        guard case .loading = phase else { return }
        word = next
        phase = next == nil ? .unavailable : .answering
        if next != nil { answerFocused = true }
        let excluded = Set(results.map(\.word.text) + (next.map { [$0.text] } ?? []))
        upcoming = Task { await RandomWords.fetch(language: current, level: currentLevel, excluding: excluded) }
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
            record(nil, explanation: nil, for: word)
            return
        }
        phase = .grading
        Task {
            let evaluation = try? await Grader.evaluate(word: word, answer: answer)
            record(evaluation?.grade, explanation: evaluation?.explanation, for: word)
        }
    }
}

struct PracticeSessionView: View {
    let session: PracticeSession

    var body: some View {
        List {
            Section {
                LabeledContent("Score", value: "\(session.score.formatted())/\(session.results.count)")
                LabeledContent("Langue", value: session.language.code)
                LabeledContent("Niveau", value: levelName(session.level))
            }
            Section("Mots") {
                PracticeResultRows(results: session.orderedResults)
            }
        }
        .navigationTitle(session.date.formatted(date: .abbreviated, time: .shortened))
    }
}

private struct SessionRow: View {
    let session: PracticeSession

    var body: some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text("\(session.language.code) · \(levelName(session.level)) · \(session.length > 0 ? "\(session.length) mots" : "Illimité")")
                Text(session.date, format: .relative(presentation: .named))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Text("\(session.score.formatted())/\(session.results.count)")
                .font(.headline.monospacedDigit())
        }
    }
}

private struct PracticeResultRows: View {
    let results: [PracticeResult]

    var body: some View {
        ForEach(results) { result in
            DisclosureGroup {
                VStack(alignment: .leading, spacing: 6) {
                    Text(result.definition.isEmpty ? "Pas de définition" : result.definition)
                    if !result.example.isEmpty {
                        Text(result.example).italic().foregroundStyle(.secondary)
                    }
                }
            } label: {
                HStack {
                    Text(result.text).font(.headline)
                    Spacer()
                    Text(result.grade?.emoji ?? "–")
                }
            }
        }
    }
}

private func levelName(_ level: Int) -> String {
    switch level {
    case 1: "Facile"
    case 2: "Moyen"
    default: "Difficile"
    }
}

private extension Grade {
    var points: Double {
        switch self {
        case .correct: 1
        case .partial: 0.5
        case .wrong: 0
        }
    }
}
