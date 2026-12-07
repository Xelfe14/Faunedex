import SwiftUI
import FlaunedexCore

/// Edit the whole recipe as plain text.
///
/// This is what makes a recipe that arrived from a chatbot the cook's own. The
/// entire thing, including everything the model wrote, is just text here:
/// rewrite a step, delete an ingredient, add three of your own, rename the
/// dish. On save it is parsed straight back into the structured recipe the app
/// stores, searches and rescales, and the card stops crediting the model.
///
/// The live counter under the editor is there so the cook can see the format
/// was understood before committing, rather than saving and discovering that a
/// heading typo swallowed the ingredients.
struct RecipeTextEditorView: View {
    let recipe: Recipe

    @Environment(RecipeStore.self) private var store
    @Environment(\.dismiss) private var dismiss

    @State private var text = ""
    @State private var showingHelp = false

    private var preview: ParsedRecipeText { RecipeTextFormat.parse(text) }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                TextEditor(text: $text)
                    .font(.system(size: 15))
                    .autocorrectionDisabled(false)
                    .padding(.horizontal, 12)

                Divider()
                summaryBar
            }
            .navigationTitle("Modifier le texte")
            .navigationBarTitleDisplayMode(.inline)
            .tint(Theme.cuisine)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Annuler") { dismiss() }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        showingHelp = true
                    } label: {
                        Image(systemName: "questionmark.circle")
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Enregistrer") {
                        store.applyFreeText(text, to: recipe)
                        dismiss()
                    }
                    .disabled(preview.draft.title.isEmpty)
                }
            }
            .sheet(isPresented: $showingHelp) { FormatHelpView() }
        }
        .onAppear {
            text = RecipeTextFormat.render(recipe.draft, notes: recipe.notes)
        }
    }

    /// What the app will actually store if the cook saves right now.
    private var summaryBar: some View {
        let parsed = preview.draft
        return HStack(spacing: 14) {
            Label("\(parsed.ingredients.count)", systemImage: "list.bullet")
            Label("\(parsed.steps.count)", systemImage: "list.number")
            if let servings = parsed.servings {
                Label("\(servings)", systemImage: "person.2")
            }
            if preview.notes != nil {
                Image(systemName: "note.text")
            }
            Spacer()
            if parsed.title.isEmpty {
                Text("Il manque un titre")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.orange)
            }
        }
        .font(.caption)
        .foregroundStyle(.secondary)
        .padding(.horizontal, 16)
        .padding(.vertical, 9)
        .background(.bar)
    }
}

/// The format, explained in the app rather than assumed.
private struct FormatHelpView: View {
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                Section {
                    example("# Tarte Tatin")
                    example("Pour 4 personnes · Préparation 20 min · Cuisson 35 min")
                    example("## Ingrédients")
                    example("- 150 g de sucre")
                    example("- 6 pommes (Reine des reinettes)")
                    example("- 2 c. à soupe d'huile d'olive")
                    example("## Préparation")
                    example("1. Faire un caramel.")
                    example("2. Laisser reposer. (20 min)")
                    example("## Mes notes")
                }
            }
            .navigationTitle("Comment écrire")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Terminé") { dismiss() }
                }
            }
        }
    }

    private func example(_ line: String) -> some View {
        Text(line)
            .font(.system(size: 13, weight: .medium, design: .monospaced))
            .foregroundStyle(Theme.cuisine)
            .padding(.vertical, 2)
    }
}
