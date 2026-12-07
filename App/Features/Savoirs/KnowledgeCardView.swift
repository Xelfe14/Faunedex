import SwiftUI
import SwiftData
import FlaunedexCore

/// One knowledge card: the picture, the text written from the passages kept,
/// the flashcard, and the conversation it came from.
struct KnowledgeCardView: View {
    @Bindable var card: KnowledgeCard

    @Environment(KnowledgeStore.self) private var store
    @Environment(\.dismiss) private var dismiss

    @Query private var categories: [KnowledgeCategory]

    @State private var noteDraft = ""
    @State private var editing = false
    @State private var confirmingDelete = false
    @State private var confirmingReset = false

    /// The card's text; a card from before passages may only have a summary.
    private var text: String {
        card.bodyFR.isEmpty ? (card.summaryFR ?? "") : card.bodyFR
    }

    var body: some View {
        List {
            heroSection
            headerSection
            if let etymology = card.etymologyFR { etymologySection(etymology) }
            if !text.isEmpty { bodySection }
            if card.isReviewable { flashcardSection }
            if !card.passages.isEmpty || store.polishing.contains(card.id) { passagesSection }
            discussionSection
            if card.notes != nil { notesSection }
            sourceSection
        }
        .listStyle(.insetGrouped)
        .navigationTitle(card.title)
        .navigationBarTitleDisplayMode(.inline)
        .tint(Theme.savoirs)
        .toolbar { toolbar }
        .animation(.default, value: card.bodyFR)
        .onAppear { noteDraft = card.notes ?? "" }
        .onDisappear(perform: commitNotes)
        .sheet(isPresented: $editing, onDismiss: { noteDraft = card.notes ?? "" }) {
            KnowledgeEditorView(card: card)
        }
        .confirmationDialog("Supprimer cette fiche ?", isPresented: $confirmingDelete, titleVisibility: .visible) {
            Button("Supprimer", role: .destructive) {
                store.delete(card)
                dismiss()
            }
            Button("Annuler", role: .cancel) {}
        }
        .confirmationDialog("Recommencer l'apprentissage ?", isPresented: $confirmingReset,
                            titleVisibility: .visible) {
            Button("Recommencer", role: .destructive) { store.resetReview(of: card) }
            Button("Annuler", role: .cancel) {}
        }
    }

    // MARK: Sections

    @ViewBuilder private var heroSection: some View {
        if card.imageURLString != nil || card.localImagePath != nil {
            Section {
                KnowledgeImage(card: card, symbol: CategoryIndex(categories).symbol(for: card.categoryKey))
                    .frame(height: 200)
                    .frame(maxWidth: .infinity)
                    .clipped()
                    .listRowInsets(EdgeInsets())
            }
        }
    }

    private var headerSection: some View {
        Section {
            VStack(alignment: .leading, spacing: 10) {
                Text(card.title.isEmpty ? "Sans titre" : card.title)
                    .font(Theme.display(24))
                HStack(spacing: 8) {
                    categoryMenu
                    Spacer(minLength: 0)
                    if card.isReviewable {
                        ReviewStatusLabel(card: card)
                        ReviewBoxMeter(box: card.reviewBox)
                    }
                }
            }
            .padding(.vertical, 4)
        }
    }

    /// The category chip doubles as the way to move the card to another one.
    private var categoryMenu: some View {
        let index = CategoryIndex(categories)
        return Menu {
            Picker("Rubrique", selection: Binding(
                get: { index.shelfKey(for: card.categoryKey) },
                set: { store.setCategory($0, for: card) }
            )) {
                ForEach(index.ordered) { category in
                    Label(category.name, systemImage: category.symbolName).tag(category.key)
                }
            }
        } label: {
            HStack(spacing: 4) {
                Chip(text: index.name(for: card.categoryKey),
                     systemImage: index.symbol(for: card.categoryKey), tint: Theme.savoirs)
                Image(systemName: "chevron.up.chevron.down")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(Theme.savoirs)
            }
        }
        .accessibilityLabel("Rubrique : \(index.name(for: card.categoryKey)). Changer de rubrique")
    }

    private func etymologySection(_ etymology: String) -> some View {
        Section {
            Label {
                Text(etymology)
                    .font(.subheadline)
                    .italic()
                    .fixedSize(horizontal: false, vertical: true)
            } icon: {
                Image(systemName: "text.book.closed").foregroundStyle(Theme.savoirs)
            }
            .accessibilityLabel("Étymologie : \(etymology)")
        }
    }

    private var bodySection: some View {
        Section {
            ForEach(Array(text.components(separatedBy: "\n\n").enumerated()), id: \.offset) { _, paragraph in
                Text(paragraph)
                    .font(.body)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private var flashcardSection: some View {
        Section {
            FlashcardView(question: card.reviewQuestion, answer: card.reviewAnswer)
                .id(card.reviewQuestion + card.reviewAnswer)
                .listRowInsets(EdgeInsets())
                .listRowBackground(Color.clear)
        }
    }

    /// What was kept, and where it went. A passage swiped away is taken out
    /// of the card, which is rewritten without it.
    private var passagesSection: some View {
        Section {
            DisclosureGroup {
                ForEach(card.passages) { passage in
                    HStack(alignment: .firstTextBaseline, spacing: 10) {
                        Image(systemName: passage.target.symbolName)
                            .foregroundStyle(passage.target.color)
                            .accessibilityLabel(passage.target.frenchLabel)
                        Text(passage.text)
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                    .swipeActions {
                        Button(role: .destructive) {
                            store.removePassage(passage, from: card)
                        } label: {
                            Label("Retirer", systemImage: "trash")
                        }
                    }
                }
            } label: {
                HStack(spacing: 10) {
                    Image(systemName: "highlighter").foregroundStyle(Theme.savoirs)
                    PassageCounters(passages: card.passages)
                    Spacer(minLength: 0)
                    if store.polishing.contains(card.id) {
                        Image(systemName: "wand.and.stars")
                            .foregroundStyle(Theme.savoirs)
                            .symbolEffect(.pulse, options: .repeating)
                    }
                }
            }
            if let error = store.polishErrors[card.id] {
                Button {
                    Task { await store.polish(card) }
                } label: {
                    Label(error, systemImage: "arrow.clockwise")
                        .font(.footnote)
                        .foregroundStyle(.orange)
                }
            }
        }
    }

    private var discussionSection: some View {
        Section {
            NavigationLink {
                KnowledgeChatView(card: card)
            } label: {
                Label {
                    HStack {
                        Text("Discussion")
                        Spacer()
                        if !card.chat.isEmpty {
                            Text("\(card.chat.count / 2)")
                                .font(.subheadline.monospacedDigit())
                                .foregroundStyle(.secondary)
                        }
                    }
                } icon: {
                    Image(systemName: "bubble.left.and.text.bubble.right.fill")
                        .foregroundStyle(Theme.savoirs)
                }
            }
        }
    }

    private var notesSection: some View {
        Section {
            Label {
                TextField("Notes", text: $noteDraft, axis: .vertical)
                    .lineLimit(1...8)
                    .font(.subheadline)
                    .onSubmit(commitNotes)
            } icon: {
                Image(systemName: "pencil.line").foregroundStyle(.secondary)
            }
        }
    }

    @ViewBuilder private var sourceSection: some View {
        if card.articleURL != nil || card.imageURLString != nil {
            Section {
                if let url = card.articleURL {
                    Link(destination: url) {
                        Label("Wikipédia", systemImage: "book")
                            .font(.subheadline)
                    }
                }
                if card.imageURLString != nil {
                    AttributionLabel(prefix: "Image", artist: card.imageArtist,
                                     licenseShort: card.imageLicenseShort,
                                     licenseURLString: card.imageLicenseURL,
                                     sourcePageURLString: card.imageSourcePageURL)
                }
            }
        }
    }

    // MARK: Toolbar

    @ToolbarContentBuilder private var toolbar: some ToolbarContent {
        ToolbarItem(placement: .topBarTrailing) {
            Button {
                store.toggleFavorite(card)
            } label: {
                Image(systemName: card.isFavorite ? "star.fill" : "star")
                    .foregroundStyle(card.isFavorite ? Theme.treasure : Theme.savoirs)
            }
            .accessibilityLabel(card.isFavorite ? "Retirer des favoris" : "Ajouter aux favoris")
        }
        ToolbarItem(placement: .topBarTrailing) {
            Menu {
                Button {
                    commitNotes()
                    editing = true
                } label: {
                    Label("Modifier la fiche", systemImage: "square.and.pencil")
                }
                Button {
                    Task { await store.refreshPicture(for: card) }
                } label: {
                    Label("Chercher une image", systemImage: "photo")
                }
                if card.reviewCount > 0 {
                    Button {
                        confirmingReset = true
                    } label: {
                        Label("Recommencer l'apprentissage", systemImage: "arrow.counterclockwise")
                    }
                }
                Divider()
                Button(role: .destructive) {
                    confirmingDelete = true
                } label: {
                    Label("Supprimer", systemImage: "trash")
                }
            } label: {
                Label("Modifier", systemImage: "ellipsis.circle")
            }
        }
    }

    private func commitNotes() {
        guard noteDraft != (card.notes ?? "") else { return }
        store.setNotes(noteDraft, on: card)
    }
}

/// The flashcard: the question, and the answer on its back. A tap turns it.
struct FlashcardView: View {
    let question: String
    let answer: String

    @State private var turned = false

    var body: some View {
        ZStack {
            side(question, target: .question)
                .opacity(turned ? 0 : 1)
            side(answer, target: .answer)
                .opacity(turned ? 1 : 0)
                .rotation3DEffect(.degrees(180), axis: (x: 0, y: 1, z: 0))
        }
        .rotation3DEffect(.degrees(turned ? 180 : 0), axis: (x: 0, y: 1, z: 0), perspective: 0.4)
        .contentShape(Rectangle())
        .onTapGesture {
            withAnimation(.spring(duration: 0.5)) { turned.toggle() }
        }
        .sensoryFeedback(.selection, trigger: turned)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(turned ? answer : question)
        .accessibilityHint("Touchez pour retourner")
        .accessibilityAddTraits(.isButton)
    }

    private func side(_ text: String, target: KnowledgePassage.Target) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Image(systemName: target.symbolName)
                .font(.title3)
                .foregroundStyle(target.color)
            Text(text)
                .font(target == .question ? Font.body.weight(.semibold) : Font.body)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, minHeight: 130, alignment: .topLeading)
        .padding(16)
        .background(target.color.opacity(0.10), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .strokeBorder(target.color.opacity(0.35), lineWidth: 1)
        )
    }
}
