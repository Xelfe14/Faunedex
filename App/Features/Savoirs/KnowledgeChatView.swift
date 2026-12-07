import SwiftUI
import UIKit
import FlaunedexCore

/// Where a kept passage goes, and how it looks wherever it is shown.
extension KnowledgePassage.Target {
    var frenchLabel: String {
        switch self {
        case .card: return "Fiche"
        case .question: return "Question"
        case .answer: return "Réponse"
        }
    }

    var symbolName: String {
        switch self {
        case .card: return "doc.text.fill"
        case .question: return "questionmark.circle.fill"
        case .answer: return "checkmark.circle.fill"
        }
    }

    var uiColor: UIColor {
        switch self {
        case .card: return .systemYellow
        case .question: return .systemPurple
        case .answer: return .systemGreen
        }
    }

    var color: Color { Color(uiColor: uiColor) }
}

/// Apprendre: a conversation with a teacher. Selecting a passage of an answer
/// offers Fiche, Question and Réponse; what is kept builds the card, which
/// Gemini rewrites into one fluid text.
struct KnowledgeChatView: View {
    /// Opened from a card: its conversation, with no way to start another.
    private let openedFromCard: Bool

    @Environment(KnowledgeStore.self) private var store
    @State private var current: KnowledgeCard?

    init(card: KnowledgeCard? = nil) {
        openedFromCard = card != nil
        _current = State(initialValue: card)
    }

    /// The card on screen, unless it was deleted meanwhile.
    private var card: KnowledgeCard? {
        guard let current, current.modelContext != nil, !current.isDeleted else { return nil }
        return current
    }

    private let ideas: [(String, String)] = [
        ("sérendipité", "character.book.closed"),
        ("Pourquoi le ciel est bleu ?", "sun.max"),
        ("La photosynthèse", "leaf"),
        ("La bataille de Marignan", "shield"),
        ("Les taux d'intérêt", "eurosign.circle"),
        ("Comment fonctionne un vaccin ?", "syringe"),
    ]

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                if let card {
                    KnowledgeConversation(card: card)
                        .padding()
                } else {
                    emptyState
                }
                Color.clear.frame(height: 1).id("end")
            }
            .scrollDismissesKeyboard(.interactively)
            .onAppear { proxy.scrollTo("end", anchor: .bottom) }
            .onChange(of: card?.chat.count) { _, _ in
                withAnimation { proxy.scrollTo("end", anchor: .bottom) }
            }
            .onChange(of: card.flatMap { store.pending[$0.id] }) { _, _ in
                withAnimation { proxy.scrollTo("end", anchor: .bottom) }
            }
        }
        .canvasBackground()
        .safeAreaInset(edge: .top) {
            if let card, !card.passages.isEmpty || store.polishing.contains(card.id) {
                CardInProgressBar(card: card, linksToCard: !openedFromCard)
            }
        }
        .safeAreaInset(edge: .bottom) {
            KnowledgeComposer(card: card) { question in
                if let card {
                    Task { await store.ask(question, on: card) }
                } else {
                    current = store.startConversation(question)
                }
            }
        }
        .navigationTitle(card?.title ?? "Apprendre")
        .navigationBarTitleDisplayMode(.inline)
        .tint(Theme.savoirs)
        .toolbar {
            if !openedFromCard, card != nil {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        if let card { store.discardIfEmpty(card) }
                        withAnimation { current = nil }
                    } label: {
                        Image(systemName: "square.and.pencil")
                    }
                    .accessibilityLabel("Nouvelle discussion")
                }
            }
        }
    }

    private var emptyState: some View {
        VStack(spacing: 28) {
            ZStack {
                Circle().fill(Theme.savoirs.opacity(0.10)).frame(width: 120, height: 120)
                Image(systemName: "bubble.left.and.text.bubble.right")
                    .font(.system(size: 46, weight: .light))
                    .foregroundStyle(Theme.savoirs)
                    .symbolEffect(.pulse, options: .repeating.speed(0.4))
            }
            .padding(.top, 48)
            HStack(spacing: 18) {
                ForEach(KnowledgePassage.Target.allCases, id: \.self) { target in
                    Image(systemName: target.symbolName)
                        .font(.title2)
                        .foregroundStyle(target.color)
                        .accessibilityLabel(target.frenchLabel)
                }
            }
            FlowRow(spacing: 8) {
                ForEach(ideas, id: \.0) { idea in
                    Button {
                        current = store.startConversation(idea.0)
                    } label: {
                        Label(idea.0, systemImage: idea.1)
                            .font(.footnote.weight(.medium))
                            .padding(.horizontal, 10).padding(.vertical, 7)
                            .background(Theme.savoirs.opacity(0.12), in: Capsule())
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(Theme.savoirs)
                    .disabled(!store.hasGeminiKey)
                }
            }
            .padding(.horizontal)
        }
        .frame(maxWidth: .infinity)
    }
}

/// The questions and the teacher's answers, with what was kept marked in
/// each answer.
struct KnowledgeConversation: View {
    let card: KnowledgeCard

    @Environment(KnowledgeStore.self) private var store

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            ForEach(card.chat) { turn in
                if turn.role == .user {
                    LearnerBubble(text: turn.text)
                } else {
                    TeacherBubble(turn: turn, card: card)
                }
            }

            if let question = store.pending[card.id] {
                LearnerBubble(text: question)
                TypingIndicator(tint: Theme.savoirs)
            }

            if let error = store.errors[card.id] {
                Label(error, systemImage: "exclamationmark.triangle")
                    .font(.footnote)
                    .foregroundStyle(.orange)
                if let question = store.failed[card.id] {
                    Button {
                        Task { await store.ask(question, on: card) }
                    } label: {
                        Label("Renvoyer", systemImage: "arrow.clockwise")
                            .font(.footnote.weight(.semibold))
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
}

private struct LearnerBubble: View {
    let text: String

    var body: some View {
        HStack {
            Spacer(minLength: 48)
            Text(text)
                .font(.subheadline)
                .foregroundStyle(.white)
                .padding(.horizontal, 12).padding(.vertical, 9)
                .background(Theme.savoirs, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        }
    }
}

/// An answer, selectable: the edit menu offers Fiche, Question and Réponse.
/// The icon under it keeps the whole answer for the card.
private struct TeacherBubble: View {
    let turn: ChatTurn
    let card: KnowledgeCard

    @Environment(KnowledgeStore.self) private var store

    private var marks: [HighlightableText.Mark] {
        card.passages
            .filter { $0.messageID == turn.id }
            .map { HighlightableText.Mark(text: $0.text, color: $0.target.uiColor) }
    }

    private var actions: [HighlightableText.Action] {
        KnowledgePassage.Target.allCases.map { target in
            HighlightableText.Action(title: target.frenchLabel, systemImage: target.symbolName) { passage in
                store.keep(passage, from: turn, as: target, on: card)
            }
        }
    }

    private var wholeAnswerKept: Bool {
        let whole = turn.text.trimmingCharacters(in: .whitespacesAndNewlines)
        return card.passages.contains { $0.text == whole && $0.target == .card }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HighlightableText(text: turn.text, marks: marks, actions: actions)
                .padding(.horizontal, 12).padding(.vertical, 9)
                .background(Theme.surface, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .strokeBorder(Color.primary.opacity(0.06), lineWidth: 1)
                )
            Button {
                store.keep(turn.text, from: turn, as: .card, on: card)
            } label: {
                Image(systemName: wholeAnswerKept ? "doc.text.fill" : "doc.badge.plus")
                    .font(.footnote.weight(.medium))
                    .foregroundStyle(wholeAnswerKept ? KnowledgePassage.Target.card.color : .secondary)
                    .padding(6)
                    .contentTransition(.symbolEffect(.replace))
            }
            .buttonStyle(.plain)
            .disabled(wholeAnswerKept)
            .accessibilityLabel("Toute la réponse sur la fiche")
        }
        .padding(.trailing, 24)
        .sensoryFeedback(.success, trigger: marks.count)
    }
}

/// The card filling up as passages are kept: its title, one counter per
/// destination, and a wand while Gemini rewrites it.
private struct CardInProgressBar: View {
    let card: KnowledgeCard
    let linksToCard: Bool

    @Environment(KnowledgeStore.self) private var store

    var body: some View {
        Group {
            if linksToCard {
                NavigationLink {
                    KnowledgeCardView(card: card)
                } label: {
                    content
                }
                .buttonStyle(.plain)
            } else {
                content
            }
        }
        .padding(.horizontal)
        .padding(.vertical, 8)
        .background(.bar)
    }

    private var content: some View {
        HStack(spacing: 12) {
            KnowledgeImage(card: card, symbol: "rectangle.stack")
                .frame(width: 36, height: 36)
                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            VStack(alignment: .leading, spacing: 3) {
                Text(card.title)
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(1)
                PassageCounters(passages: card.passages)
            }
            Spacer(minLength: 0)
            if store.polishing.contains(card.id) {
                Image(systemName: "wand.and.stars")
                    .foregroundStyle(Theme.savoirs)
                    .symbolEffect(.pulse, options: .repeating)
                    .accessibilityLabel("Réécriture en cours")
            } else if linksToCard {
                Image(systemName: "chevron.right")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(.tertiary)
            }
        }
        .contentShape(Rectangle())
    }
}

/// How many passages went to each destination, as coloured icons.
struct PassageCounters: View {
    let passages: [KnowledgePassage]

    var body: some View {
        HStack(spacing: 10) {
            ForEach(KnowledgePassage.Target.allCases, id: \.self) { target in
                let count = passages.filter { $0.target == target }.count
                Label("\(count)", systemImage: target.symbolName)
                    .font(.caption2.weight(.semibold).monospacedDigit())
                    .foregroundStyle(count > 0 ? target.color : Color.secondary.opacity(0.5))
                    .contentTransition(.numericText())
                    .animation(.snappy, value: count)
                    .accessibilityLabel("\(target.frenchLabel) : \(count)")
            }
        }
        .labelStyle(.titleAndIcon)
    }
}

/// The field where questions are typed, pinned under the conversation.
private struct KnowledgeComposer: View {
    let card: KnowledgeCard?
    let send: (String) -> Void

    @Environment(KnowledgeStore.self) private var store
    @State private var question = ""

    private var busy: Bool { card.map { store.pending[$0.id] != nil } ?? false }
    private var canSend: Bool {
        store.hasGeminiKey && !busy && !question.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var body: some View {
        HStack(alignment: .bottom, spacing: 8) {
            TextField(store.hasGeminiKey ? (card == nil ? "Une question, un mot…" : "Une autre question…")
                                         : "Clé Gemini : Réglages",
                      text: $question, axis: .vertical)
                .lineLimit(1...4)
                .padding(.horizontal, 12).padding(.vertical, 9)
                .background(Theme.surface, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                .disabled(!store.hasGeminiKey)
                .onSubmit(submit)
            Button(action: submit) {
                Image(systemName: "arrow.up.circle.fill")
                    .font(.system(size: 32))
            }
            .disabled(!canSend)
            .accessibilityLabel("Envoyer")
        }
        .padding(.horizontal)
        .padding(.vertical, 8)
        .background(.bar)
        .tint(Theme.savoirs)
    }

    private func submit() {
        guard canSend else { return }
        let text = question
        question = ""
        send(text)
    }
}
