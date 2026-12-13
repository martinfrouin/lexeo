import SwiftData
import SwiftUI

struct ReviewRequest: Identifiable {
    let id = UUID()
    let firstWordID: UUID?
}

struct HomeView: View {
    @Query(sort: \Word.createdAt, order: .reverse) private var words: [Word]
    @Query private var sessions: [PracticeSession]
    @AppStorage("language") private var language: Language = .fr
    @State private var newWord = ""
    @State private var review: ReviewRequest?
    @State private var showSettings = false
    @State private var showPractice = false
    @FocusState private var addFocused: Bool
    private let router = Router.shared

    private var active: [Word] { words.filter { !$0.mastered } }
    private var mastered: [Word] { words.filter(\.mastered) }
    private var streak: Int { PracticeSession.streak(sessions) }
    private var dueCount: Int { active.filter { $0.due <= .now || $0.pendingAnswer != nil }.count }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    HStack {
                        Picker("Langue", selection: $language) {
                            ForEach(Language.allCases) { Text($0.code).tag($0) }
                        }
                        .pickerStyle(.segmented)
                        .frame(width: 90)
                        TextField(language == .fr ? "Un mot à définir…" : "Un mot anglais à traduire…", text: $newWord)
                            .focused($addFocused)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .submitLabel(.done)
                            .onSubmit(add)
                    }
                    if dueCount > 0 {
                        Button {
                            review = ReviewRequest(firstWordID: nil)
                        } label: {
                            ActionRow(
                                title: "Réviser",
                                subtitle: "\(dueCount) mot\(dueCount > 1 ? "s" : "") à revoir",
                                systemImage: "brain.head.profile",
                                color: .accentColor
                            )
                        }
                    }
                    Button {
                        showPractice = true
                    } label: {
                        ActionRow(
                            title: "S'entraîner",
                            subtitle: streak > 0 ? "🔥 \(streak) jour\(streak > 1 ? "s" : "") d'affilée" : "Des mots au hasard",
                            systemImage: "shuffle",
                            color: .orange
                        )
                    }
                }

                if !active.isEmpty {
                    Section("À apprendre") {
                        ForEach(active) { WordRow(word: $0) }
                            .onDelete { delete($0, from: active) }
                    }
                }
                if !mastered.isEmpty {
                    Section("Assimilés") {
                        ForEach(mastered) { WordRow(word: $0) }
                            .onDelete { delete($0, from: mastered) }
                    }
                }
            }
            .scrollDismissesKeyboard(.immediately)
            .contentMargins(.top, 8, for: .scrollContent)
            .navigationBarTitleDisplayMode(.inline)
            .navigationDestination(for: Word.self) { WordDetailView(word: $0) }
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Text("Lexeo")
                        .font(.system(size: 26, weight: .black, design: .serif))
                        .foregroundStyle(Color.accentColor)
                        .fixedSize()
                }
                .sharedBackgroundVisibility(.hidden)
                ToolbarItem(placement: .primaryAction) {
                    Button("Réglages", systemImage: "gearshape") { showSettings = true }
                }
            }
            .sheet(isPresented: $showSettings) { SettingsView() }
            .fullScreenCover(isPresented: $showPractice) { PracticeView() }
            .fullScreenCover(item: $review) { ReviewView(firstWordID: $0.firstWordID) }
            .onAppear { addFocused = true }
            .onChange(of: router.reviewWordID) { _, id in
                guard let id else { return }
                router.reviewWordID = nil
                guard showSettings else {
                    review = ReviewRequest(firstWordID: id)
                    return
                }
                showSettings = false
                Task {
                    // A full-screen cover can't be presented until the sheet has finished dismissing.
                    try? await Task.sleep(for: .milliseconds(600))
                    review = ReviewRequest(firstWordID: id)
                }
            }
        }
    }

    private func add() {
        let text = newWord
        newWord = ""
        addFocused = true
        Task { await Store.addWord(text, language: language) }
    }

    private func delete(_ offsets: IndexSet, from list: [Word]) {
        for index in offsets { Store.context.delete(list[index]) }
        try? Store.context.save()
        NotificationService.reschedule()
    }
}

private struct ActionRow: View {
    let title: String
    let subtitle: String
    let systemImage: String
    let color: Color

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: systemImage)
                .font(.body.weight(.semibold))
                .foregroundStyle(.white)
                .frame(width: 32, height: 32)
                .background(color.gradient, in: .rect(cornerRadius: 8))
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.headline).foregroundStyle(Color.primary)
                Text(subtitle).font(.subheadline).foregroundStyle(Color.secondary)
            }
            Spacer()
            Image(systemName: "chevron.right")
                .font(.footnote.weight(.semibold))
                .foregroundStyle(Color(.tertiaryLabel))
        }
    }
}

private struct WordRow: View {
    let word: Word

    var body: some View {
        NavigationLink(value: word) {
            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text(word.text).font(.headline)
                    Text(word.language.code).font(.caption2).foregroundStyle(.secondary)
                    Spacer()
                    if word.mastered {
                        Image(systemName: "checkmark.seal.fill").foregroundStyle(.green)
                    } else {
                        Text(word.due, format: .relative(presentation: .named))
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }
                Text(summary).font(.subheadline).foregroundStyle(.secondary).lineLimit(2)
            }
        }
    }

    private var summary: String {
        if !word.definition.isEmpty { return word.definition }
        return word.lookupDone ? "Pas de définition trouvée, touche pour l'écrire" : "Recherche de la définition…"
    }
}
