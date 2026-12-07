import SwiftUI
import FlaunedexCore

/// Write a card from scratch, or rewrite one: the same parts as the card.
///
/// Whatever the model wrote, what is stored after saving is what the learner
/// typed, and a card that came from Gemini is marked as edited.
struct KnowledgeEditorView: View {
    /// Nil to write a new card.
    let card: KnowledgeCard?
    /// The category a new card starts in, such as the one the list is
    /// filtered on.
    var defaultCategoryKey: String? = nil

    @Environment(KnowledgeStore.self) private var store
    @Environment(\.dismiss) private var dismiss

    @State private var title = ""
    @State private var categoryKey: String?
    @State private var etymology = ""
    @State private var bodyText = ""
    @State private var question = ""
    @State private var answer = ""
    @State private var notes = ""
    @State private var loaded = false

    private var canSave: Bool {
        !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Titre", text: $title)
                        .font(.headline)
                    CategoryPicker(selection: $categoryKey)
                }

                Section {
                    Label {
                        TextField("Étymologie", text: $etymology, axis: .vertical)
                            .lineLimit(1...6)
                    } icon: {
                        Image(systemName: "text.book.closed").foregroundStyle(Theme.savoirs)
                    }
                }

                Section {
                    Label {
                        TextField("Texte", text: $bodyText, axis: .vertical)
                            .lineLimit(4...20)
                    } icon: {
                        Image(systemName: KnowledgePassage.Target.card.symbolName)
                            .foregroundStyle(KnowledgePassage.Target.card.color)
                    }
                }

                Section {
                    Label {
                        TextField("Question", text: $question, axis: .vertical)
                            .lineLimit(1...3)
                    } icon: {
                        Image(systemName: KnowledgePassage.Target.question.symbolName)
                            .foregroundStyle(KnowledgePassage.Target.question.color)
                    }
                    Label {
                        TextField("Réponse", text: $answer, axis: .vertical)
                            .lineLimit(1...4)
                    } icon: {
                        Image(systemName: KnowledgePassage.Target.answer.symbolName)
                            .foregroundStyle(KnowledgePassage.Target.answer.color)
                    }
                }

                Section {
                    Label {
                        TextField("Notes", text: $notes, axis: .vertical)
                            .lineLimit(2...8)
                    } icon: {
                        Image(systemName: "pencil.line").foregroundStyle(.secondary)
                    }
                }
            }
            .navigationTitle(card == nil ? "Nouvelle fiche" : "Modifier la fiche")
            .navigationBarTitleDisplayMode(.inline)
            .tint(Theme.savoirs)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Annuler") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Enregistrer", action: save)
                        .disabled(!canSave)
                }
            }
            .onAppear(perform: load)
        }
    }

    private func load() {
        guard !loaded else { return }
        loaded = true
        guard let card else {
            categoryKey = defaultCategoryKey ?? KnowledgeStore.fallbackKey
            return
        }
        title = card.title
        categoryKey = card.categoryKey
        etymology = card.etymologyFR ?? ""
        bodyText = card.bodyFR
        question = card.question ?? ""
        answer = card.answer ?? ""
        notes = card.notes ?? ""
    }

    private func save() {
        // Fields from before cards were written from passages are no longer
        // shown, and kept as they were.
        let draft = KnowledgeDraft(
            title: title,
            summaryFR: card?.summaryFR,
            etymologyFR: etymology,
            bodyFR: bodyText,
            keyPointsFR: card?.keyPoints ?? [],
            questionFR: question,
            answerFR: answer,
            funFactFR: card?.funFactFR,
            wikipediaQuery: card?.wikipediaQuery,
            tags: card?.tags ?? []
        )
        let key = categoryKey ?? KnowledgeStore.fallbackKey
        if let card {
            store.applyEdit(draft, categoryKey: key, notes: notes, to: card)
        } else {
            let created = store.create(draft, categoryKey: key, notes: notes)
            // A card written by hand gets a picture too, if Wikipedia has one.
            Task { await store.attachPicture(to: created, query: created.title) }
        }
        dismiss()
    }
}
