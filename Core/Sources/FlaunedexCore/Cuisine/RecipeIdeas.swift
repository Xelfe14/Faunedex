import Foundation

/// One dish offered when the request is general ("un sandwich végétarien"),
/// to pick from before the recipe is written.
public struct RecipeProposal: Sendable, Equatable, Hashable, Identifiable {
    public var title: String
    /// One sentence: what it is, and what sets it apart from the others.
    public var pitch: String
    public var minutes: Int?

    public var id: String { title }

    public init(title: String, pitch: String, minutes: Int? = nil) {
        self.title = title
        self.pitch = pitch
        self.minutes = minutes
    }
}

/// What an open request returns: the recipe of a precise dish, or several
/// dishes to choose from for a general one.
public enum RecipeAnswer: Sendable, Equatable {
    case recipe(RecipeDraft)
    case proposals([RecipeProposal])
}

/// The schema and instruction that let the model answer a general request with
/// a choice of dishes instead of one recipe.
public enum RecipeIdeas {

    /// Offered when the request names no number.
    public static let defaultCount = 4
    public static let maxCount = 10

    public static let propertyOrder = ["mode", "propositions", "recette"]

    /// Either `propositions` or `recette` is filled, as `mode` says.
    public static var responseSchema: JSONValue {
        let proposal: JSONValue = .obj([
            ("type", .str("object")),
            ("properties", .obj([
                ("titre", .obj([("type", .str("string"))])),
                ("description", .obj([("type", .str("string"))])),
                ("minutes", .obj([("type", .str("integer")), ("nullable", .bool(true))])),
            ])),
            ("required", .strings(["titre", "description", "minutes"])),
            ("propertyOrdering", .strings(["titre", "description", "minutes"])),
        ])
        var recipe = RecipeSchema.responseSchema
        if case .object(let pairs) = recipe {
            recipe = .object(pairs + [JSONValue.Pair("nullable", .bool(true))])
        }
        return .obj([
            ("type", .str("object")),
            ("properties", .obj([
                ("mode", .obj([("type", .str("string")), ("enum", .strings(["recette", "propositions"]))])),
                ("propositions", .obj([
                    ("type", .str("array")), ("items", proposal), ("nullable", .bool(true)),
                ])),
                ("recette", recipe),
            ])),
            ("required", .strings(propertyOrder)),
            ("propertyOrdering", .strings(propertyOrder)),
        ])
    }

    /// Appended to the request so the model chooses between the two answers.
    public static let instruction = """
    Si la demande est générale (un type de plat, une envie vague : « un sandwich végétarien », \
    « un dessert d'hiver », « quelque chose avec des courgettes ») ou si elle demande plusieurs \
    idées, des variantes ou des alternatives, réponds en mode « propositions » : des plats précis \
    et vraiment différents les uns des autres, chacun avec son nom dans « titre », une phrase qui \
    donne envie et dit ce qui le distingue dans « description », et son temps total en minutes. \
    Si un nombre est demandé (« montre-moi 6 alternatives »), donne exactement ce nombre, \(maxCount) \
    au plus ; sinon \(defaultCount). « recette » vaut alors null. \
    Si la demande désigne un plat précis, réponds en mode « recette » avec la recette complète, \
    et « propositions » vaut null.
    """

    private struct Payload: Decodable {
        struct Proposal: Decodable {
            let titre: String?
            let description: String?
            let minutes: Int?
        }
        let mode: String?
        let propositions: [Proposal]?
        let recette: GeneratedRecipe?
    }

    /// Decode the answer. A recipe wins when both came back; proposals with no
    /// title are dropped, and more than `maxCount` are cut.
    public static func parsePayload(_ data: Data) throws -> RecipeAnswer {
        let payload: Payload
        do {
            payload = try JSONDecoder().decode(Payload.self, from: data)
        } catch {
            throw FlaunedexNetworkError.decoding("Recipe answer payload: \(error)")
        }
        let proposals = (payload.propositions ?? []).compactMap { raw -> RecipeProposal? in
            guard let title = raw.titre?.trimmingCharacters(in: .whitespacesAndNewlines), !title.isEmpty else {
                return nil
            }
            return RecipeProposal(title: title,
                                  pitch: raw.description?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "",
                                  minutes: raw.minutes)
        }
        if let recipe = payload.recette, payload.mode != "propositions" || proposals.isEmpty {
            return .recipe(recipe.toDraft())
        }
        guard !proposals.isEmpty else {
            throw FlaunedexNetworkError.decoding("Recipe answer: neither a recipe nor proposals")
        }
        return .proposals(Array(proposals.prefix(maxCount)))
    }
}
