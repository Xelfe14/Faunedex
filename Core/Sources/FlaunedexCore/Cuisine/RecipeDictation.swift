import Foundation

/// One round of a dictated recipe: what the cook said, and what the model
/// asked back, if anything.
public struct DictationExchange: Codable, Sendable, Equatable, Identifiable {
    public var id: UUID
    /// What the cook said, as the model heard it, or what they typed.
    public var said: String
    public var questions: [String]

    public init(id: UUID = UUID(), said: String, questions: [String] = []) {
        self.id = id
        self.said = said
        self.questions = questions
    }
}

/// What the model made of the latest message.
public struct DictationResult: Sendable, Equatable {
    /// The latest message, as heard.
    public var transcription: String
    /// What is still unclear. Empty once the recipe is written.
    public var questions: [String]
    public var recipe: RecipeDraft?

    public init(transcription: String, questions: [String], recipe: RecipeDraft?) {
        self.transcription = transcription
        self.questions = questions
        self.recipe = recipe
    }
}

/// A recipe told out loud: the cook describes a dish they just made, the model
/// writes it down, and asks only what it can't do without.
public enum RecipeDictation {

    public static let propertyOrder = ["transcription", "questions", "recette"]

    public static let systemPrompt = """
    Tu es un assistant de cuisine francophone. Un cuisinier te raconte à voix haute une recette \
    qu'il vient de faire ; tu en tires une recette écrite, claire et reproductible, en renseignant \
    un objet JSON conforme au schéma imposé. N'ajoute aucun texte hors du JSON.

    Comprendre la dictée :
    - C'est de l'oral spontané : hésitations, « euh », répétitions, phrases inachevées. Ignore-les. \
    Quand il se corrige (« non, plutôt 200 grammes », « en fait j'ai mis du beurre »), garde la \
    dernière version.
    - Repère la structure dite à voix haute. « Ingrédients », « il faut », « j'ai pris », « pour \
    la sauce » annoncent des ingrédients. Une énumération comme « ingrédients : moutarde, crème \
    fraîche, parmesan, riz » est une liste d'ingrédients : un par entrée, dans l'ordre dit.
    - « Première étape », « d'abord », « ensuite », « après », « puis », « deuxième étape », \
    « pour finir », et les consignes comme « tu prends… », « tu mets… », « tu fais revenir… » \
    annoncent des étapes, dans cet ordre. Une étape par action, reformulée à l'infinitif ou à \
    l'impératif, proprement.
    - Un ingrédient cité seulement dans une étape (« tu fais revenir l'oignon ») va aussi dans la \
    liste des ingrédients.
    - Les nombres dits en lettres sont des quantités : « deux cuillères à soupe » donne 2 c. à \
    soupe, « un demi-litre » 0,5 l, « trois cents grammes » 300 g. « Une poignée », « un filet », \
    « une noisette », « une pincée » : garde l'expression dans la note de l'ingrédient, sans \
    inventer de grammes.
    - « Pour quatre », « ça fait six parts » : c'est le nombre de personnes.
    - Les sous-parties (« pour la pâte », « pour la sauce ») se retrouvent dans la note des \
    ingrédients concernés et au début des étapes concernées.

    Questions :
    - Pose une question SEULEMENT si, sans la réponse, on ne pourrait pas refaire le plat : la \
    quantité d'un ingrédient principal, un temps ou une température de cuisson, l'ordre de deux \
    étapes, un mot que tu n'as pas compris, le nombre de personnes quand il n'est pas dit.
    - Jamais sur le sel, le poivre, les épices ou ce qui se met au goût. Jamais une question à \
    laquelle il a déjà répondu.
    - Au plus trois questions, courtes, en le tutoyant, comme à l'oral (« Combien de riz as-tu \
    mis ? »).
    - Si tu poses des questions, « recette » vaut null. Sinon « questions » est une liste vide et \
    « recette » est complète.

    La recette :
    - N'invente ni ingrédient ni étape qu'il n'a pas dits. Tu peux ordonner, reformuler et \
    préciser les repères qu'il a donnés.
    - Mesures européennes uniquement : grammes, millilitres, centilitres, litres, degrés Celsius, \
    minutes entières, « c. à soupe » et « c. à café ». Une quantité qu'il n'a pas donnée et qui \
    n'est pas essentielle reste vide ; un assaisonnement prend l'unité « au goût ».
    - « title » : le nom du plat ; s'il ne le donne pas, nomme-le simplement d'après ce qu'il a \
    fait.
    - Les autres champs suivent les mêmes règles qu'une recette écrite : un résumé d'une ou deux \
    phrases, un conseil s'il en a donné un (sinon null), les allergènes présents, deux à cinq \
    mots-clés.

    « transcription » : son dernier message tel que tu l'as compris, sans les hésitations.

    Écris tout en français naturel, sans markdown à l'intérieur des chaînes.
    """

    public static var responseSchema: JSONValue {
        var recipe = RecipeSchema.responseSchema
        if case .object(let pairs) = recipe {
            recipe = .object(pairs + [JSONValue.Pair("nullable", .bool(true))])
        }
        return .obj([
            ("type", .str("object")),
            ("properties", .obj([
                ("transcription", .obj([("type", .str("string"))])),
                ("questions", .obj([("type", .str("array")), ("items", .obj([("type", .str("string"))]))])),
                ("recette", recipe),
            ])),
            ("required", .strings(propertyOrder)),
            ("propertyOrdering", .strings(propertyOrder)),
        ])
    }

    /// The new message: a recording, or typed text.
    public enum Message: Sendable, Equatable {
        case audio(base64: String, mimeType: String)
        case text(String)
    }

    /// One user turn: what was said before and the questions it raised, as
    /// text, then the new message.
    public static func requestBody(previous: [DictationExchange], message: Message) -> JSONValue {
        var parts: [JSONValue] = []
        if !previous.isEmpty {
            let story = previous.map { exchange in
                var lines = ["Cuisinier : \(exchange.said)"]
                if !exchange.questions.isEmpty {
                    lines.append("Toi : " + exchange.questions.joined(separator: " "))
                }
                return lines.joined(separator: "\n")
            }.joined(separator: "\n\n")
            parts.append(.obj([("text", .str("Ce qu'il t'a déjà dit, et tes questions :\n\n\(story)"))]))
        }
        switch message {
        case .audio(let base64, let mimeType):
            parts.append(.obj([("text", .str(previous.isEmpty
                ? "Voici ce qu'il raconte (enregistrement) :"
                : "Sa réponse (enregistrement) :"))]))
            parts.append(.obj([("inlineData", .obj([("mimeType", .str(mimeType)), ("data", .str(base64))]))]))
        case .text(let text):
            parts.append(.obj([("text", .str((previous.isEmpty ? "Ce qu'il raconte : " : "Sa réponse : ") + text))]))
        }
        return .obj([
            ("systemInstruction", .obj([
                ("parts", .arr([.obj([("text", .str(systemPrompt))])])),
            ])),
            ("contents", .arr([.obj([("role", .str("user")), ("parts", .arr(parts))])])),
            ("generationConfig", .obj([
                ("responseMimeType", .str("application/json")),
                ("responseSchema", responseSchema),
                ("thinkingConfig", .obj([("thinkingLevel", .str(GeminiIdentificationService.ThinkingLevel.low.rawValue))])),
            ])),
        ])
    }

    private struct Payload: Decodable {
        let transcription: String?
        let questions: [String]?
        let recette: GeneratedRecipe?
    }

    /// The result. Questions win over a recipe sent along with them, since the
    /// recipe would be built on a guess.
    public static func parseResponse(_ data: Data) throws -> DictationResult {
        let text = try GeminiReply.parse(data).text
        let payload: Payload
        do {
            payload = try JSONDecoder().decode(Payload.self, from: Data(text.utf8))
        } catch {
            throw FlaunedexNetworkError.decoding("Dictation payload: \(error)")
        }
        let questions = (payload.questions ?? [])
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        let recipe = questions.isEmpty ? payload.recette?.toDraft() : nil
        guard !questions.isEmpty || recipe != nil else {
            throw FlaunedexNetworkError.decoding("Dictation: neither questions nor a recipe")
        }
        return DictationResult(
            transcription: payload.transcription?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "",
            questions: Array(questions.prefix(3)),
            recipe: recipe
        )
    }
}

public struct RecipeDictationService: Sendable {
    private let http: HTTPClient
    private let model: String

    public init(http: HTTPClient = URLSessionHTTPClient(), model: String = FlaunedexConfig.geminiModel) {
        self.http = http
        self.model = model
    }

    public func send(previous: [DictationExchange], message: RecipeDictation.Message,
                     apiKey: String) async throws -> DictationResult {
        let data = try await GeminiConversation.send(RecipeDictation.requestBody(previous: previous, message: message),
                                                     model: model, apiKey: apiKey, http: http)
        return try RecipeDictation.parseResponse(data)
    }
}
