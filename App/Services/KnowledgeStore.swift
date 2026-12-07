import Foundation
import SwiftData
import Observation
import FlaunedexCore

/// The Savoirs section's brain: the conversations of Apprendre, the passages
/// the learner keeps from them, the card Gemini writes from those passages,
/// its picture from Wikipedia, and every review.
///
/// It mirrors `RecipeStore`. The prompts, schemas, parsing and scheduling live
/// in FlaunedexCore and are tested there; this layer does the parts that need
/// SwiftData, the Keychain and the file system.
@MainActor
@Observable
final class KnowledgeStore {
    private let context: ModelContext
    private let keys: APIKeys
    private let teacher = KnowledgeChatService()
    private let writer = KnowledgeCardWriterService()
    private let pictures = DishPhotoService()
    private let images = PhotoStore(folder: "Knowledge")

    /// A picture is being looked for.
    var isWorking = false
    /// The question in flight on a card, shown while the answer is written.
    var pending: [UUID: String] = [:]
    /// The last failure on a card, in French.
    var errors: [UUID: String] = [:]
    /// The question that failed, so it can be sent again without retyping it.
    var failed: [UUID: String] = [:]
    /// Cards whose text is being rewritten from their passages.
    var polishing: Set<UUID> = []
    /// The last rewrite that failed, in French.
    var polishErrors: [UUID: String] = [:]
    private var polishTasks: [UUID: Task<Void, Never>] = [:]

    init(context: ModelContext, keys: APIKeys) {
        self.context = context
        self.keys = keys
        ensureCategories()
        discardAbandonedConversations()
    }

    /// Where a card goes when it has no category, and where the cards of a
    /// deleted category move to.
    nonisolated static let fallbackKey = KnowledgeTheme.divers.rawValue

    var hasGeminiKey: Bool { keys.hasGeminiKey }

    // MARK: The conversation

    /// Start a conversation on a new card, titled with the question until the
    /// card is written. `categoryKey` puts it on a shelf the model won't move
    /// it from.
    @discardableResult
    func startConversation(_ question: String, categoryKey: String? = nil) -> KnowledgeCard? {
        let text = question.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return nil }
        let card = KnowledgeCard(title: String(text.prefix(80)), source: .gemini)
        card.originalPrompt = text
        card.categoryKey = categoryKey ?? Self.fallbackKey
        card.categoryChosen = categoryKey != nil
        context.insert(card)
        save()
        Task { await ask(text, on: card) }
        return card
    }

    /// Ask the teacher, with the conversation so far. The question and its
    /// answer are kept only once the answer has arrived.
    func ask(_ question: String, on card: KnowledgeCard) async {
        let text = question.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, pending[card.id] == nil else { return }
        errors[card.id] = nil
        failed[card.id] = nil
        guard keys.hasGeminiKey else {
            errors[card.id] = "Ajoutez votre clé Gemini dans Réglages."
            failed[card.id] = text
            return
        }
        pending[card.id] = text
        defer { pending[card.id] = nil }
        // A card written before conversations existed starts one from its text.
        var history = card.chat
        if history.isEmpty, !card.bodyFR.isEmpty {
            history = [ChatTurn(role: .user, text: card.title), ChatTurn(role: .model, text: card.bodyFR)]
        }
        do {
            let reply = try await teacher.ask(history: history, question: text, apiKey: keys.geminiKey)
            card.chat.append(ChatTurn(role: .user, text: text))
            card.chat.append(ChatTurn(reply: reply))
            card.updatedAt = .now
            save()
        } catch {
            errors[card.id] = SpeciesChatStore.frenchMessage(for: error)
            failed[card.id] = text
        }
    }

    /// A conversation abandoned before its first answer leaves nothing behind.
    func discardIfEmpty(_ card: KnowledgeCard) {
        guard card.chat.isEmpty, card.passages.isEmpty, !card.isReviewable, pending[card.id] == nil else { return }
        errors[card.id] = nil
        failed[card.id] = nil
        delete(card)
    }

    /// Conversations whose first question never got an answer, left by an
    /// earlier launch.
    private func discardAbandonedConversations() {
        let cards = (try? context.fetch(FetchDescriptor<KnowledgeCard>())) ?? []
        let abandoned = cards.filter {
            $0.source == .gemini && $0.chat.isEmpty && $0.passages.isEmpty && !$0.isReviewable
        }
        guard !abandoned.isEmpty else { return }
        abandoned.forEach { context.delete($0) }
        save()
    }

    // MARK: Kept passages

    /// Keep a passage of an answer for the card, or for either side of its
    /// flashcard, then have the card rewritten from everything kept.
    func keep(_ passage: String, from turn: ChatTurn?, as target: KnowledgePassage.Target, on card: KnowledgeCard) {
        let text = passage.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty,
              !card.passages.contains(where: { $0.text == text && $0.target == target }) else { return }
        adoptWrittenContent(of: card)
        card.passages.append(KnowledgePassage(text: text, target: target, messageID: turn?.id))
        card.updatedAt = .now
        save()
        schedulePolish(card)
    }

    func removePassage(_ passage: KnowledgePassage, from card: KnowledgeCard) {
        card.passages.removeAll { $0.id == passage.id }
        card.updatedAt = .now
        save()
        schedulePolish(card)
    }

    /// A card written before passages existed (by the model or by hand) keeps
    /// its text: it becomes the first passages, so keeping one more adds to
    /// the card instead of replacing it.
    private func adoptWrittenContent(of card: KnowledgeCard) {
        guard card.passages.isEmpty else { return }
        let body = card.bodyFR.trimmingCharacters(in: .whitespacesAndNewlines)
        if !body.isEmpty {
            card.passages.append(KnowledgePassage(text: body, target: .card, messageID: nil))
        }
        if let question = card.question?.trimmingCharacters(in: .whitespacesAndNewlines), !question.isEmpty {
            card.passages.append(KnowledgePassage(text: question, target: .question, messageID: nil))
        }
        if let answer = card.answer?.trimmingCharacters(in: .whitespacesAndNewlines), !answer.isEmpty {
            card.passages.append(KnowledgePassage(text: answer, target: .answer, messageID: nil))
        }
    }

    /// Passages often come in a row: wait a moment, so one rewrite covers them.
    private func schedulePolish(_ card: KnowledgeCard) {
        polishTasks[card.id]?.cancel()
        polishTasks[card.id] = Task { [weak self] in
            try? await Task.sleep(for: .seconds(1.5))
            guard !Task.isCancelled else { return }
            await self?.polish(card)
        }
    }

    /// Have Gemini link the kept passages into the card's text, and write its
    /// flashcard, title and, unless the learner chose it, its category.
    func polish(_ card: KnowledgeCard) async {
        polishErrors[card.id] = nil
        guard !card.passages.isEmpty else {
            card.bodyFR = ""
            card.question = nil
            card.answer = nil
            save()
            return
        }
        guard keys.hasGeminiKey else {
            polishErrors[card.id] = "Ajoutez votre clé Gemini dans Réglages."
            return
        }
        polishing.insert(card.id)
        defer { polishing.remove(card.id) }

        let categories = allCategories()
        let names = categories.map(\.name)
        let kept = card.passages
        let input = KnowledgeCardInput(subject: card.originalPrompt ?? card.title, conversation: card.chat,
                                       passages: kept, categories: names)
        do {
            let written = try await writer.write(input, apiKey: keys.geminiKey)
            // A passage kept or removed meanwhile has its own rewrite coming.
            guard card.passages == kept, !Task.isCancelled else { return }
            card.title = written.title
            card.bodyFR = written.textFR
            card.question = written.questionFR
            card.answer = written.answerFR
            if let etymology = written.etymologyFR { card.etymologyFR = etymology }
            card.summaryFR = nil
            card.keyPoints = []
            card.funFactFR = nil
            if !card.categoryChosen,
               let index = KnowledgeCategoryMatch.index(of: written.category, in: names) {
                card.categoryKey = categories[index].key
            }
            card.updatedAt = .now
            save()
            if card.imageURLString == nil {
                await attachPicture(to: card, query: written.title)
            }
        } catch {
            guard !Task.isCancelled else { return }
            polishErrors[card.id] = Self.frenchMessage(for: error)
        }
    }

    // MARK: The learner's own edits

    /// A card the learner wrote themselves, with no model involved. Only
    /// created once they save, so an abandoned editor leaves nothing behind.
    @discardableResult
    func create(_ draft: KnowledgeDraft, categoryKey: String, notes: String) -> KnowledgeCard {
        let card = KnowledgeCard(title: draft.title, source: .manual)
        context.insert(card)
        applyEdit(draft, categoryKey: categoryKey, notes: notes, to: card)
        return card
    }

    /// Replace the card's content with what the learner typed. A card the
    /// model wrote is re-marked as edited, so it never again claims otherwise.
    func applyEdit(_ draft: KnowledgeDraft, categoryKey: String, notes: String, to card: KnowledgeCard) {
        card.apply(draft)
        if card.categoryKey != categoryKey { card.categoryChosen = true }
        card.categoryKey = categoryKey
        // The text typed is now the card: a passage kept later adds to it
        // rather than rewriting it from the earlier passages.
        polishTasks[card.id]?.cancel()
        card.passages = []
        if draft.wikipediaQuery == nil { card.wikipediaQuery = nil }
        let trimmed = notes.trimmingCharacters(in: .whitespacesAndNewlines)
        card.notes = trimmed.isEmpty ? nil : trimmed
        if card.source == .gemini { card.source = .edited }
        save()
    }

    func setNotes(_ notes: String, on card: KnowledgeCard) {
        let trimmed = notes.trimmingCharacters(in: .whitespacesAndNewlines)
        card.notes = trimmed.isEmpty ? nil : trimmed
        card.updatedAt = .now
        save()
    }

    func toggleFavorite(_ card: KnowledgeCard) {
        card.isFavorite.toggle()
        save()
    }

    func delete(_ card: KnowledgeCard) {
        if let path = card.localImagePath { images.delete(path) }
        context.delete(card)
        save()
    }

    // MARK: Categories

    func allCategories() -> [KnowledgeCategory] {
        let all = (try? context.fetch(FetchDescriptor<KnowledgeCategory>())) ?? []
        return all.sorted { ($0.sortIndex, $0.createdAt) < ($1.sortIndex, $1.createdAt) }
    }

    func category(forKey key: String) -> KnowledgeCategory? {
        allCategories().first { $0.key == key }
    }

    /// Start a new collection with the eleven first categories, and merge the
    /// copies of a category that iCloud may bring from another device.
    ///
    /// Only an empty collection is seeded, so a category the learner deleted
    /// stays deleted. Divers is always kept, as the place cards fall back to.
    func ensureCategories() {
        let all = ((try? context.fetch(FetchDescriptor<KnowledgeCategory>())) ?? [])
            .sorted { $0.createdAt < $1.createdAt }
        if all.isEmpty {
            for (index, theme) in KnowledgeTheme.allCases.enumerated() {
                context.insert(KnowledgeCategory(key: theme.rawValue, name: theme.frenchLabel,
                                                 symbolName: theme.symbolName, sortIndex: index))
            }
            save()
            return
        }
        var seen = Set<String>()
        for category in all {
            if seen.contains(category.key) {
                context.delete(category)
            } else {
                seen.insert(category.key)
            }
        }
        if !seen.contains(Self.fallbackKey) {
            let divers = KnowledgeTheme.divers
            context.insert(KnowledgeCategory(key: Self.fallbackKey, name: divers.frenchLabel,
                                             symbolName: divers.symbolName,
                                             sortIndex: (all.map(\.sortIndex).max() ?? 0) + 1))
        }
        save()
    }

    /// A new category, last in the list. A name already in use returns that
    /// category instead of making a twin.
    @discardableResult
    func createCategory(name: String, symbolName: String) -> KnowledgeCategory? {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let existing = allCategories()
        if let index = KnowledgeCategoryMatch.index(of: trimmed, in: existing.map(\.name)) {
            return existing[index]
        }
        let category = KnowledgeCategory(key: UUID().uuidString, name: trimmed, symbolName: symbolName,
                                         sortIndex: (existing.map(\.sortIndex).max() ?? -1) + 1)
        context.insert(category)
        save()
        return category
    }

    func updateCategory(_ category: KnowledgeCategory, name: String, symbolName: String) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty { category.name = trimmed }
        category.symbolName = symbolName
        save()
    }

    /// Delete a category; its cards move to Divers rather than disappearing.
    func deleteCategory(_ category: KnowledgeCategory) {
        guard category.key != Self.fallbackKey else { return }
        let key = category.key
        let cards = (try? context.fetch(FetchDescriptor<KnowledgeCard>(
            predicate: #Predicate { $0.themeRaw == key }))) ?? []
        for card in cards { card.categoryKey = Self.fallbackKey }
        context.delete(category)
        save()
    }

    /// Persist an order arranged by hand.
    func persistCategoryOrder(_ ordered: [KnowledgeCategory]) {
        for (index, category) in ordered.enumerated() where category.sortIndex != index {
            category.sortIndex = index
        }
        save()
    }

    /// Move one card to another shelf.
    func setCategory(_ key: String, for card: KnowledgeCard) {
        card.categoryKey = key
        card.categoryChosen = true
        card.updatedAt = .now
        save()
    }

    // MARK: Review

    func record(_ rating: ReviewRating, for card: KnowledgeCard, now: Date = .now) {
        card.review = ReviewScheduler.review(card.review, rating: rating, now: now)
        save()
    }

    /// Put a card back at the start, as if it had never been reviewed.
    func resetReview(of card: KnowledgeCard) {
        card.review = ReviewState()
        save()
    }

    // MARK: Picture

    /// Illustrate the card with the lead image of the matching Wikipedia
    /// article, credited, and keep the article as the "en savoir plus" link.
    /// Uses the same lookup as recipe photographs.
    func attachPicture(to card: KnowledgeCard, query: String) async {
        guard let photo = await pictures.photo(for: query) else { return }
        card.imageURLString = photo.imageURL.absoluteString
        card.thumbURLString = photo.thumbnailURL?.absoluteString
        card.articleURLString = photo.articleURL?.absoluteString
        card.imageArtist = photo.attribution?.artist
        card.imageLicenseShort = photo.attribution?.licenseShortName
        card.imageLicenseURL = photo.attribution?.licenseURL
        card.imageSourcePageURL = photo.attribution?.sourcePageURL
        card.wikipediaQuery = query
        save()

        let target = photo.thumbnailURL ?? photo.imageURL
        if let data = await download(target) {
            card.localImagePath = try? images.save(data, id: card.id)
            save()
        }
    }

    func refreshPicture(for card: KnowledgeCard) async {
        isWorking = true
        defer { isWorking = false }
        await attachPicture(to: card, query: card.wikipediaQuery ?? card.title)
    }

    func localImageData(for card: KnowledgeCard) -> Data? {
        card.localImagePath.flatMap { images.load($0) }
    }

    private func download(_ url: URL) async -> Data? {
        var request = URLRequest(url: url)
        request.setValue(FlaunedexConfig.userAgent, forHTTPHeaderField: "User-Agent")
        guard let (data, response) = try? await URLSession.shared.data(for: request),
              let http = response as? HTTPURLResponse,
              (200..<300).contains(http.statusCode),
              !data.isEmpty else { return nil }
        return data
    }

    // MARK: Plumbing

    private func save() {
        try? context.save()
    }

    /// Turn a networking failure into something the learner can act on.
    static func frenchMessage(for error: Error) -> String {
        if let network = error as? FlaunedexNetworkError, case .decoding = network {
            return "La fiche reçue était illisible. Réessayez."
        }
        return RecipeStore.frenchMessage(for: error)
    }
}
