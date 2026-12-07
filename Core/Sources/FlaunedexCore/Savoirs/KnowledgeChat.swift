import Foundation

/// A passage of an answer the learner kept, and where they put it: on the
/// card itself, or on either side of its flashcard.
public struct KnowledgePassage: Codable, Sendable, Equatable, Identifiable {
    public enum Target: String, Codable, Sendable, CaseIterable {
        case card
        case question
        case answer
    }

    public var id: UUID
    public var text: String
    public var target: Target
    /// The answer it was taken from, so the passage stays marked there.
    public var messageID: UUID?
    public var date: Date

    public init(id: UUID = UUID(), text: String, target: Target, messageID: UUID?, date: Date = .now) {
        self.id = id
        self.text = text
        self.target = target
        self.messageID = messageID
        self.date = date
    }
}

/// The teacher the learner talks with in Apprendre.
public enum KnowledgeChatPrompt {

    public static let systemPrompt = """
    Tu es un professeur francophone, rigoureux et vivant. Un apprenant te pose des questions pour \
    comprendre un sujet ; tu lui réponds comme dans une conversation, et il gardera les passages \
    qui lui plaisent pour en faire une fiche de révision.

    Règles :
    - Réponds en français, en texte simple : de courts paragraphes séparés par une ligne vide, \
    sans titres, sans gras, sans listes à puces, sans markdown.
    - Va à l'essentiel : d'abord l'idée principale en une ou deux phrases, puis ce qui l'explique, \
    puis un exemple concret si cela aide. En général 80 à 200 mots ; plus seulement si on te le \
    demande.
    - Écris des phrases qui se comprennent seules, pour qu'un passage sorti de la réponse garde \
    son sens.
    - Uniquement des faits établis. N'invente jamais une date, un chiffre ni une citation ; si un \
    point est débattu ou incertain, dis-le.
    - Quand on te demande ce que veut dire un mot ou une expression, donne la définition, puis un \
    paragraphe qui commence par « Étymologie : » : la langue d'origine, la forme et le sens \
    premiers, et le chemin jusqu'au sens actuel. Si l'origine est inconnue ou discutée, dis-le, \
    sans l'inventer.
    - Aux questions suivantes, réponds dans le fil de la conversation, sans répéter ce que tu as \
    déjà dit.
    """
}

/// Sends the learner's question to Gemini with the conversation so far.
public struct KnowledgeChatService: Sendable {
    private let http: HTTPClient
    private let model: String

    public init(http: HTTPClient = URLSessionHTTPClient(), model: String = FlaunedexConfig.geminiModel) {
        self.http = http
        self.model = model
    }

    public static func requestBody(history: [ChatTurn], question: String) -> JSONValue {
        .obj([
            ("systemInstruction", .obj([
                ("parts", .arr([.obj([("text", .str(KnowledgeChatPrompt.systemPrompt))])])),
            ])),
            ("contents", .arr(GeminiConversation.contents(history: history, question: question))),
            ("generationConfig", .obj([
                ("thinkingConfig", .obj([("thinkingLevel", .str(GeminiIdentificationService.ThinkingLevel.low.rawValue))])),
            ])),
        ])
    }

    public func ask(history: [ChatTurn], question: String, apiKey: String) async throws -> GeminiReply {
        let data = try await GeminiConversation.send(Self.requestBody(history: history, question: question),
                                                     model: model, apiKey: apiKey, http: http)
        return try GeminiReply.parse(data)
    }
}

// MARK: - Writing the card from the passages

/// What the card is written from: the subject, the conversation (for the
/// title, the category and the etymology only) and the passages kept.
public struct KnowledgeCardInput: Sendable, Equatable {
    public var subject: String
    public var conversation: [ChatTurn]
    public var passages: [KnowledgePassage]
    public var categories: [String]

    public init(subject: String, conversation: [ChatTurn], passages: [KnowledgePassage], categories: [String]) {
        self.subject = subject
        self.conversation = conversation
        self.passages = passages
        self.categories = categories
    }
}

/// The card as written from the passages.
public struct KnowledgeCardOutput: Sendable, Equatable {
    public var title: String
    public var category: String?
    public var etymologyFR: String?
    /// The passages kept for the card, joined into one fluid text.
    public var textFR: String
    public var questionFR: String?
    public var answerFR: String?

    public init(title: String, category: String?, etymologyFR: String?, textFR: String,
                questionFR: String?, answerFR: String?) {
        self.title = title
        self.category = category
        self.etymologyFR = etymologyFR
        self.textFR = textFR
        self.questionFR = questionFR
        self.answerFR = answerFR
    }
}

/// Turns the passages the learner picked out of a conversation into a card:
/// copied passages read as fragments, so the model links them into a text,
/// keeping their words and adding nothing of its own.
public enum KnowledgeCardWriter {

    public static let propertyOrder = ["titre", "rubrique", "etymologie", "fiche", "question", "reponse"]

    public static let systemPrompt = """
    Tu mets en forme la fiche de révision d'un apprenant, à partir des passages qu'il a lui-même \
    choisis dans une conversation avec son professeur. Tu renseignes un objet JSON conforme au \
    schéma imposé, sans aucun texte autour.

    Règles :
    - « fiche » : relie les passages marqués FICHE en un texte court et fluide, dans l'ordre le \
    plus logique. Garde leurs mots autant que possible : ajoute seulement les mots de liaison \
    nécessaires, accorde ce qui doit l'être, supprime les répétitions. N'ajoute AUCUNE information \
    qui n'est pas dans ces passages. Paragraphes courts séparés par une ligne vide. Sans passage \
    FICHE, une chaîne vide.
    - « question » : une seule question de révision, sur l'idée principale et jamais sur un \
    détail, à laquelle on ne répond pas par oui ou non. S'il y a des passages QUESTION, c'est leur \
    contenu, reformulé en une vraie question claire. Sinon, écris la question à laquelle les \
    passages RÉPONSE, ou à défaut la fiche, répondent. Sans aucun passage, null.
    - « reponse » : la réponse, en une à trois phrases. S'il y a des passages RÉPONSE, relie-les \
    de façon fluide, sans rien y ajouter. Sinon, tire-la de la fiche. Sans aucun passage, null.
    - « titre » : le nom du sujet, court (deux à six mots).
    - « rubrique » : celle qui convient le mieux, parmi la liste imposée.
    - « etymologie » : si le sujet est un mot ou une expression et que la conversation en donne \
    l'étymologie, reprends-la en deux à quatre phrases ; sinon null. Ne l'invente jamais.

    Écris en français naturel et soigné, sans markdown à l'intérieur des chaînes.
    """

    public static func responseSchema(categories: [String]) -> JSONValue {
        func string(nullable: Bool = false) -> JSONValue {
            var pairs: [(String, JSONValue)] = [("type", .str("string"))]
            if nullable { pairs.append(("nullable", .bool(true))) }
            return .obj(pairs)
        }
        var category: [(String, JSONValue)] = [("type", .str("string"))]
        if !categories.isEmpty { category.append(("enum", .strings(categories))) }
        return .obj([
            ("type", .str("object")),
            ("properties", .obj([
                ("titre", string()),
                ("rubrique", .obj(category)),
                ("etymologie", string(nullable: true)),
                ("fiche", string()),
                ("question", string(nullable: true)),
                ("reponse", string(nullable: true)),
            ])),
            ("required", .strings(propertyOrder)),
            ("propertyOrdering", .strings(propertyOrder)),
        ])
    }

    /// The conversation sent along is cut to its end past this many
    /// characters: it is there for the title and the etymology, not the text.
    static let conversationLimit = 6000

    public static func userInstruction(_ input: KnowledgeCardInput) -> String {
        var conversation = input.conversation
            .map { "\($0.role == .user ? "Apprenant" : "Professeur") : \($0.text)" }
            .joined(separator: "\n\n")
        if conversation.count > conversationLimit {
            conversation = "…" + conversation.suffix(conversationLimit)
        }
        let labels: [KnowledgePassage.Target: String] = [.card: "FICHE", .question: "QUESTION", .answer: "RÉPONSE"]
        let passages = input.passages
            .map { "\(labels[$0.target] ?? "FICHE") : « \($0.text) »" }
            .joined(separator: "\n")
        return """
        Sujet de départ : \(input.subject)

        Conversation (pour le titre, la rubrique et l'étymologie seulement) :
        \(conversation.isEmpty ? "(aucune)" : conversation)

        Passages choisis, dans l'ordre où l'apprenant les a gardés :
        \(passages.isEmpty ? "(aucun)" : passages)
        """
    }

    public static func requestBody(_ input: KnowledgeCardInput) -> JSONValue {
        .obj([
            ("systemInstruction", .obj([
                ("parts", .arr([.obj([("text", .str(systemPrompt))])])),
            ])),
            ("contents", .arr([
                .obj([
                    ("role", .str("user")),
                    ("parts", .arr([.obj([("text", .str(userInstruction(input)))])])),
                ]),
            ])),
            ("generationConfig", .obj([
                ("responseMimeType", .str("application/json")),
                ("responseSchema", responseSchema(categories: input.categories)),
                ("thinkingConfig", .obj([("thinkingLevel", .str(GeminiIdentificationService.ThinkingLevel.low.rawValue))])),
            ])),
        ])
    }

    private struct Payload: Decodable {
        let titre: String?
        let rubrique: String?
        let etymologie: String?
        let fiche: String?
        let question: String?
        let reponse: String?
    }

    public static func parseResponse(_ data: Data) throws -> KnowledgeCardOutput {
        let text = try GeminiReply.parse(data).text
        let payload: Payload
        do {
            payload = try JSONDecoder().decode(Payload.self, from: Data(text.utf8))
        } catch {
            throw FlaunedexNetworkError.decoding("Card payload: \(error)")
        }
        func clean(_ value: String?) -> String? {
            guard let trimmed = value?.trimmingCharacters(in: .whitespacesAndNewlines), !trimmed.isEmpty else {
                return nil
            }
            return trimmed
        }
        return KnowledgeCardOutput(
            title: clean(payload.titre) ?? "Sans titre",
            category: clean(payload.rubrique),
            etymologyFR: clean(payload.etymologie),
            textFR: clean(payload.fiche) ?? "",
            questionFR: clean(payload.question),
            answerFR: clean(payload.reponse)
        )
    }
}

public struct KnowledgeCardWriterService: Sendable {
    private let http: HTTPClient
    private let model: String

    public init(http: HTTPClient = URLSessionHTTPClient(), model: String = FlaunedexConfig.geminiModel) {
        self.http = http
        self.model = model
    }

    public func write(_ input: KnowledgeCardInput, apiKey: String) async throws -> KnowledgeCardOutput {
        let data = try await GeminiConversation.send(KnowledgeCardWriter.requestBody(input),
                                                     model: model, apiKey: apiKey, http: http)
        return try KnowledgeCardWriter.parseResponse(data)
    }
}
