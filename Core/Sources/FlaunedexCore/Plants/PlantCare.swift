import Foundation

/// How much light a plant wants, from full sun to shade.
public enum PlantLight: String, Codable, Sendable, CaseIterable {
    case direct = "soleil_direct"
    case bright = "lumineux"
    case medium = "mi_ombre"
    case low = "ombre"

    /// Suns drawn on the card: 4 for full sun, down to 1 for shade.
    public var level: Int {
        switch self {
        case .direct: return 4
        case .bright: return 3
        case .medium: return 2
        case .low: return 1
        }
    }

    public var frenchLabel: String {
        switch self {
        case .direct: return "Plein soleil"
        case .bright: return "Lumineux, sans soleil direct"
        case .medium: return "Mi-ombre"
        case .low: return "Peu de lumière"
        }
    }
}

/// One thing to keep an eye on, beyond water and light.
public struct PlantWatch: Codable, Sendable, Hashable {
    public enum Kind: String, Codable, Sendable, CaseIterable {
        case temperature = "temperature"
        case humidity = "humidite"
        case pests = "nuisibles"
        case toxicity = "toxicite"
        case feeding = "engrais"
        case repotting = "rempotage"
        case other = "autre"
    }

    public var kind: Kind
    public var text: String

    public init(kind: Kind, text: String) {
        self.kind = kind
        self.text = text
    }
}

/// A plant's care card: how often to water and how to tell, where to put it
/// and how to tell, and up to three things to watch. Short on purpose: it is
/// read at a glance, the conversation is there for the rest.
public struct PlantCare: Codable, Sendable, Equatable {
    /// Waterings a month in spring and summer.
    public var waterPerMonthGrowing: Int
    /// Waterings a month in autumn and winter.
    public var waterPerMonthResting: Int
    /// How to tell it is time to water, and how much.
    public var whenToWater: String
    public var tooMuchWater: [String]
    public var tooLittleWater: [String]
    public var light: PlantLight
    /// Where to put it, in a sentence.
    public var placement: String
    public var tooMuchLight: [String]
    public var tooLittleLight: [String]
    public var watch: [PlantWatch]

    public init(waterPerMonthGrowing: Int, waterPerMonthResting: Int, whenToWater: String,
                tooMuchWater: [String], tooLittleWater: [String], light: PlantLight, placement: String,
                tooMuchLight: [String], tooLittleLight: [String], watch: [PlantWatch]) {
        self.waterPerMonthGrowing = waterPerMonthGrowing
        self.waterPerMonthResting = waterPerMonthResting
        self.whenToWater = whenToWater
        self.tooMuchWater = tooMuchWater
        self.tooLittleWater = tooLittleWater
        self.light = light
        self.placement = placement
        self.tooMuchLight = tooMuchLight
        self.tooLittleLight = tooLittleLight
        self.watch = watch
    }

    /// The card in a few lines, for the conversation's briefing.
    public var summaryFR: String {
        var lines = [
            "Arrosage : \(waterPerMonthGrowing) fois par mois au printemps et en été, \(waterPerMonthResting) en automne et en hiver. \(whenToWater)",
            "Trop d'eau : \(tooMuchWater.joined(separator: " ; ")). Manque d'eau : \(tooLittleWater.joined(separator: " ; ")).",
            "Lumière : \(light.frenchLabel). \(placement)",
            "Trop de lumière : \(tooMuchLight.joined(separator: " ; ")). Pas assez : \(tooLittleLight.joined(separator: " ; ")).",
        ]
        if !watch.isEmpty {
            lines.append("À surveiller : \(watch.map(\.text).joined(separator: " "))")
        }
        return lines.joined(separator: "\n")
    }
}

/// The plant the card is written for: what it was identified as, and the
/// owner's photo of it.
public struct PlantCareInput: Sendable, Equatable {
    public var frenchName: String?
    public var scientificName: String
    public var family: String?
    public var photo: InlineImage?

    public init(frenchName: String?, scientificName: String, family: String? = nil, photo: InlineImage? = nil) {
        self.frenchName = frenchName
        self.scientificName = scientificName
        self.family = family
        self.photo = photo
    }
}

/// Writes the care card for a plant at home, as JSON held to a schema.
public enum PlantCareWriter {

    public static let propertyOrder = [
        "arrosages_mois_croissance", "arrosages_mois_repos", "quand_arroser", "trop_d_eau", "manque_d_eau",
        "lumiere", "emplacement", "trop_de_lumiere", "pas_assez_de_lumiere", "a_surveiller",
    ]

    /// Signs kept per list, and points to watch: the card stays short even if
    /// the model writes more.
    static let maxSigns = 3
    static let maxWatch = 3

    public static let systemPrompt = """
    Tu rédiges la fiche d'entretien d'une plante chez un particulier, en France, cultivée en pot \
    (d'intérieur, ou de balcon si la photo le montre). Tu renseignes un objet JSON conforme au \
    schéma imposé, sans aucun texte autour.

    La fiche se lit d'un coup d'œil : droit au but, concrète, propre à cette plante, sans phrase \
    d'introduction ni conseil général.

    Règles :
    - « arrosages_mois_croissance » : combien de fois par mois arroser au printemps et en été ; \
    « arrosages_mois_repos » : en automne et en hiver. Des nombres entiers réalistes pour une \
    plante en pot dans un logement chauffé.
    - « quand_arroser » : en une phrase, le geste qui dit qu'il est temps d'arroser (le doigt dans \
    la terre et à quelle profondeur, le poids du pot, l'aspect des feuilles…) et combien d'eau donner.
    - « trop_d_eau » et « manque_d_eau » : deux ou trois signes visibles chacun, de trois à huit mots.
    - « lumiere » : le niveau qui lui convient, parmi la liste imposée. « emplacement » : où la \
    placer, en une phrase courte (l'orientation de la fenêtre, la distance).
    - « trop_de_lumiere » et « pas_assez_de_lumiere » : deux signes visibles chacun, de trois à huit mots.
    - « a_surveiller » : un à trois points vraiment importants pour cette plante, rien d'évident : \
    la température minimale, l'humidité de l'air, les nuisibles courants, la toxicité pour les \
    chats, les chiens ou les enfants… Chacun en une phrase courte, avec sa catégorie.
    - Uniquement des faits établis pour cette espèce. Pas de markdown dans les chaînes.
    """

    public static func responseSchema() -> JSONValue {
        let string: JSONValue = .obj([("type", .str("string"))])
        let count: JSONValue = .obj([("type", .str("integer")), ("minimum", .int(0)), ("maximum", .int(30))])
        let signs: JSONValue = .obj([("type", .str("array")), ("items", string)])
        let watch: JSONValue = .obj([
            ("type", .str("object")),
            ("properties", .obj([
                ("categorie", .obj([("type", .str("string")),
                                    ("enum", .strings(PlantWatch.Kind.allCases.map(\.rawValue)))])),
                ("texte", string),
            ])),
            ("required", .strings(["categorie", "texte"])),
            ("propertyOrdering", .strings(["categorie", "texte"])),
        ])
        return .obj([
            ("type", .str("object")),
            ("properties", .obj([
                ("arrosages_mois_croissance", count),
                ("arrosages_mois_repos", count),
                ("quand_arroser", string),
                ("trop_d_eau", signs),
                ("manque_d_eau", signs),
                ("lumiere", .obj([("type", .str("string")),
                                  ("enum", .strings(PlantLight.allCases.map(\.rawValue)))])),
                ("emplacement", string),
                ("trop_de_lumiere", signs),
                ("pas_assez_de_lumiere", signs),
                ("a_surveiller", .obj([("type", .str("array")), ("items", watch)])),
            ])),
            ("required", .strings(propertyOrder)),
            ("propertyOrdering", .strings(propertyOrder)),
        ])
    }

    public static func userInstruction(_ input: PlantCareInput) -> String {
        let name = input.frenchName.map { "\($0) (\(input.scientificName))" } ?? input.scientificName
        var lines = ["Plante : \(name)."]
        if let family = input.family { lines.append("Famille : \(family).") }
        if input.photo != nil { lines.append("La photo jointe est cette plante chez son propriétaire.") }
        lines.append("Rédige sa fiche d'entretien.")
        return lines.joined(separator: "\n")
    }

    public static func requestBody(_ input: PlantCareInput) -> JSONValue {
        var parts: [JSONValue] = []
        if let photo = input.photo { parts.append(photo.part) }
        parts.append(.obj([("text", .str(userInstruction(input)))]))
        return .obj([
            ("systemInstruction", .obj([
                ("parts", .arr([.obj([("text", .str(systemPrompt))])])),
            ])),
            ("contents", .arr([.obj([("role", .str("user")), ("parts", .arr(parts))])])),
            ("generationConfig", .obj([
                ("responseMimeType", .str("application/json")),
                ("responseSchema", responseSchema()),
                ("thinkingConfig", .obj([("thinkingLevel", .str(GeminiIdentificationService.ThinkingLevel.low.rawValue))])),
            ])),
        ])
    }

    private struct Payload: Decodable {
        struct Watch: Decodable {
            let categorie: String?
            let texte: String?
        }
        let arrosages_mois_croissance: Int?
        let arrosages_mois_repos: Int?
        let quand_arroser: String?
        let trop_d_eau: [String]?
        let manque_d_eau: [String]?
        let lumiere: String?
        let emplacement: String?
        let trop_de_lumiere: [String]?
        let pas_assez_de_lumiere: [String]?
        let a_surveiller: [Watch]?
    }

    public static func parseResponse(_ data: Data) throws -> PlantCare {
        let text = try GeminiReply.parse(data).text
        let payload: Payload
        do {
            payload = try JSONDecoder().decode(Payload.self, from: Data(text.utf8))
        } catch {
            throw FlaunedexNetworkError.decoding("Care payload: \(error)")
        }
        func clean(_ value: String?) -> String {
            (value ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        }
        func signs(_ values: [String]?) -> [String] {
            Array((values ?? []).map(clean).filter { !$0.isEmpty }.prefix(maxSigns))
        }
        func count(_ value: Int?) -> Int { min(max(value ?? 0, 0), 30) }

        let care = PlantCare(
            waterPerMonthGrowing: count(payload.arrosages_mois_croissance),
            waterPerMonthResting: count(payload.arrosages_mois_repos),
            whenToWater: clean(payload.quand_arroser),
            tooMuchWater: signs(payload.trop_d_eau),
            tooLittleWater: signs(payload.manque_d_eau),
            light: payload.lumiere.flatMap(PlantLight.init(rawValue:)) ?? .bright,
            placement: clean(payload.emplacement),
            tooMuchLight: signs(payload.trop_de_lumiere),
            tooLittleLight: signs(payload.pas_assez_de_lumiere),
            watch: Array((payload.a_surveiller ?? []).compactMap { item -> PlantWatch? in
                let text = clean(item.texte)
                guard !text.isEmpty else { return nil }
                return PlantWatch(kind: item.categorie.flatMap(PlantWatch.Kind.init(rawValue:)) ?? .other, text: text)
            }.prefix(maxWatch))
        )
        guard !care.whenToWater.isEmpty || !care.placement.isEmpty else {
            throw FlaunedexNetworkError.decoding("Care payload: empty card")
        }
        return care
    }
}

public struct PlantCareService: Sendable {
    private let http: HTTPClient
    private let model: String

    public init(http: HTTPClient = URLSessionHTTPClient(), model: String = FlaunedexConfig.geminiModel) {
        self.http = http
        self.model = model
    }

    public func write(_ input: PlantCareInput, apiKey: String) async throws -> PlantCare {
        let data = try await GeminiConversation.send(PlantCareWriter.requestBody(input),
                                                     model: model, apiKey: apiKey, http: http)
        return try PlantCareWriter.parseResponse(data)
    }
}

// MARK: - The conversation about a plant

/// A photo the owner sent in the conversation, kept by the app under `name`.
public struct ChatPhoto: Codable, Sendable, Equatable, Identifiable {
    public var id: UUID
    /// The user message it was sent with.
    public var messageID: UUID
    public var name: String

    public init(id: UUID = UUID(), messageID: UUID, name: String) {
        self.id = id
        self.messageID = messageID
        self.name = name
    }
}

/// What the gardener knows before the first question.
public struct PlantChatContext: Sendable, Equatable {
    public var name: String
    public var scientificName: String
    public var care: PlantCare?

    public init(name: String, scientificName: String, care: PlantCare? = nil) {
        self.name = name
        self.scientificName = scientificName
        self.care = care
    }
}

public enum PlantChatPrompt {

    public static let systemPrompt = """
    Tu es un jardinier expert des plantes d'intérieur et de balcon. Tu aides un particulier à \
    prendre soin d'une de ses plantes, dont tu as la photo et la fiche d'entretien. Il peut \
    t'envoyer de nouvelles photos : une feuille jaunie, une tache, la terre, les racines…

    Règles :
    - Réponds en français, en texte simple : de courtes phrases, sans titres, sans gras, sans \
    listes à puces, sans markdown. En général deux à cinq phrases.
    - Va droit au but : la cause la plus probable d'abord, puis quoi faire, concrètement, maintenant.
    - Appuie-toi sur ce que tu vois réellement sur les photos. Si elles ne suffisent pas pour \
    trancher, dis précisément quoi vérifier (la terre à deux centimètres, le dessous des feuilles, \
    les racines…).
    - Reste cohérent avec la fiche d'entretien ; si une photo montre qu'elle ne convient pas à \
    cette plante-là, dis-le.
    - Uniquement des faits établis. Signale la toxicité pour les animaux et les enfants quand \
    c'est utile, et n'indique un produit de traitement qu'avec la façon de l'utiliser sans danger.
    """

    public static func briefing(_ context: PlantChatContext) -> String {
        var lines = ["Plante : \(context.name) (\(context.scientificName))."]
        if let care = context.care {
            lines.append("Sa fiche d'entretien :\n\(care.summaryFR)")
        }
        lines.append("La première photo est cette plante chez son propriétaire. Réponds maintenant à ses questions.")
        return lines.joined(separator: "\n")
    }
}

/// Sends a question about a plant, with its photo, its card, the conversation
/// so far and the photos sent along the way.
public struct PlantChatService: Sendable {
    private let http: HTTPClient
    private let model: String

    public init(http: HTTPClient = URLSessionHTTPClient(), model: String = FlaunedexConfig.geminiModel) {
        self.http = http
        self.model = model
    }

    public static func requestBody(context: PlantChatContext, history: [ChatTurn], question: String,
                                   plantPhoto: InlineImage?, images: [UUID: [InlineImage]] = [:],
                                   questionImages: [InlineImage] = []) -> JSONValue {
        var leading: [JSONValue] = [.obj([("text", .str(PlantChatPrompt.briefing(context)))])]
        if let plantPhoto { leading.append(plantPhoto.part) }
        let contents = GeminiConversation.contents(history: history, question: question, leading: leading,
                                                   images: images, questionImages: questionImages)
        return .obj([
            ("systemInstruction", .obj([
                ("parts", .arr([.obj([("text", .str(PlantChatPrompt.systemPrompt))])])),
            ])),
            ("contents", .arr(contents)),
            ("generationConfig", .obj([
                ("thinkingConfig", .obj([("thinkingLevel", .str(GeminiIdentificationService.ThinkingLevel.low.rawValue))])),
            ])),
        ])
    }

    public func ask(context: PlantChatContext, history: [ChatTurn], question: String, plantPhoto: InlineImage?,
                    images: [UUID: [InlineImage]], questionImages: [InlineImage], apiKey: String) async throws -> GeminiReply {
        let body = Self.requestBody(context: context, history: history, question: question, plantPhoto: plantPhoto,
                                    images: images, questionImages: questionImages)
        let data = try await GeminiConversation.send(body, model: model, apiKey: apiKey, http: http)
        return try GeminiReply.parse(data)
    }
}
