import SwiftUI
import UIKit

struct WordDetailView: View {
    @Bindable var word: Word
    @State private var showDictionary = false
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        Form {
            Section("Mot") {
                TextField("Mot", text: $word.text)
                Picker("Langue", selection: Binding(get: { word.language }, set: { word.language = $0 })) {
                    ForEach(Language.allCases) { Text($0.code).tag($0) }
                }
            }
            Section("Définition") {
                TextField("Définition", text: $word.definition, axis: .vertical)
                    .lineLimit(3...12)
                TextField("Exemple", text: $word.example, axis: .vertical)
                    .lineLimit(1...6)
                    .italic()
                    .foregroundStyle(.secondary)
                Button("Rechercher à nouveau", systemImage: "arrow.clockwise") {
                    Task { await Store.fetchDefinition(for: word) }
                }
                if UIReferenceLibraryViewController.dictionaryHasDefinition(forTerm: word.text) {
                    Button("Voir dans le dictionnaire", systemImage: "book") { showDictionary = true }
                }
            }
            Section("Progression") {
                if word.mastered {
                    Label("Assimilé", systemImage: "checkmark.seal.fill").foregroundStyle(.green)
                } else {
                    LabeledContent("Prochaine révision") {
                        Text(word.due, format: .dateTime.day().month().hour().minute())
                    }
                }
                LabeledContent("Révisions", value: "\(word.reviews.count)")
            }
            if !word.reviews.isEmpty {
                Section("Historique") {
                    ForEach(word.reviews.sorted { $0.date > $1.date }) { entry in
                        NavigationLink {
                            ReviewEntryView(entry: entry)
                        } label: {
                            VStack(alignment: .leading, spacing: 2) {
                                HStack {
                                    Text("\(entry.grade.emoji) \(entry.grade.label)")
                                    Spacer()
                                    Text(entry.date, format: .dateTime.day().month())
                                        .foregroundStyle(.secondary)
                                }
                                if let answer = entry.answer, !answer.isEmpty {
                                    Text(answer).font(.caption).foregroundStyle(.secondary)
                                }
                            }
                        }
                    }
                }
            }
            Section {
                Button("Supprimer le mot", role: .destructive) {
                    Store.context.delete(word)
                    try? Store.context.save()
                    NotificationService.reschedule()
                    dismiss()
                }
            }
        }
        .navigationTitle(word.text)
        .navigationBarTitleDisplayMode(.inline)
        .sheet(isPresented: $showDictionary) { DictionaryView(term: word.text) }
        .task {
            if word.example.isEmpty && word.lookupDone { await Store.fetchExample(for: word) }
        }
        .onDisappear { try? Store.context.save() }
    }
}

struct ReviewEntryView: View {
    let entry: ReviewEntry

    var body: some View {
        Form {
            Section {
                Text("\(entry.grade.emoji) \(entry.grade.label)").font(.title3.bold())
                LabeledContent("Date") {
                    Text(entry.date, format: .dateTime.day().month().year().hour().minute())
                }
                if let nextDue = entry.nextDue {
                    LabeledContent("Révision suivante prévue") {
                        Text(nextDue, format: .dateTime.day().month().year())
                    }
                }
            }
            Section("Ta réponse") {
                Text(entry.answer?.isEmpty == false ? entry.answer! : "Pas de réponse.")
            }
            if let explanation = entry.explanation, !explanation.isEmpty {
                Section("Explication") { Text(explanation) }
            }
            if let word = entry.word {
                Section("Définition") {
                    Text(word.definition.isEmpty ? "Aucune définition enregistrée." : word.definition)
                    if !word.example.isEmpty {
                        Text(word.example).italic().foregroundStyle(.secondary)
                    }
                }
            }
        }
        .navigationTitle(entry.word?.text ?? "Révision")
        .navigationBarTitleDisplayMode(.inline)
    }
}

struct DictionaryView: UIViewControllerRepresentable {
    let term: String

    func makeUIViewController(context: Context) -> UIReferenceLibraryViewController {
        UIReferenceLibraryViewController(term: term)
    }

    func updateUIViewController(_ controller: UIReferenceLibraryViewController, context: Context) {}
}
