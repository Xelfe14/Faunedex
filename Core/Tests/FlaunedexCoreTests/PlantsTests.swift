import Testing
import Foundation
@testable import FlaunedexCore

/// The plants at home: the care card written for one, and the conversation
/// about it, with the photos sent along the way.
struct PlantsTests {

    private func object(_ body: JSONValue) throws -> [String: Any] {
        try #require(try JSONSerialization.jsonObject(with: body.encoded()) as? [String: Any])
    }

    private func parts(_ content: [String: Any]) -> [[String: Any]] {
        (content["parts"] as? [[String: Any]]) ?? []
    }

    private func envelope(_ payload: Any) throws -> Data {
        let text = String(decoding: try JSONSerialization.data(withJSONObject: payload), as: UTF8.self)
        return try JSONSerialization.data(withJSONObject: ["candidates": [["content": ["parts": [["text": text]]]]]])
    }

    private var card: [String: Any] { [
        "arrosages_mois_croissance": 4,
        "arrosages_mois_repos": 2,
        "quand_arroser": " Quand les 3 premiers cm de terre sont secs, jusqu'à ce que l'eau coule dessous. ",
        "trop_d_eau": ["Feuilles jaunes en bas", "Terre qui sent le moisi", "Tiges molles", "Un de trop"],
        "manque_d_eau": ["Feuilles qui pendent", "  "],
        "lumiere": "lumineux",
        "emplacement": "À un mètre d'une fenêtre est.",
        "trop_de_lumiere": ["Taches brûlées"],
        "pas_assez_de_lumiere": ["Feuilles sans découpes"],
        "a_surveiller": [
            ["categorie": "toxicite", "texte": "Toxique pour les chats."],
            ["categorie": "inconnue", "texte": "Essuyer les feuilles."],
            ["categorie": "nuisibles", "texte": " "],
            ["categorie": "temperature", "texte": "Jamais sous 12 °C."],
            ["categorie": "humidite", "texte": "Un quatrième point."],
        ],
    ] }

    // MARK: The care card

    @Test func theCardIsReadAndKeptShort() throws {
        let care = try PlantCareWriter.parseResponse(try envelope(card))
        #expect(care.waterPerMonthGrowing == 4)
        #expect(care.waterPerMonthResting == 2)
        #expect(care.whenToWater == "Quand les 3 premiers cm de terre sont secs, jusqu'à ce que l'eau coule dessous.")
        #expect(care.tooMuchWater == ["Feuilles jaunes en bas", "Terre qui sent le moisi", "Tiges molles"])
        #expect(care.tooLittleWater == ["Feuilles qui pendent"])
        #expect(care.light == .bright)
        #expect(care.watch == [
            PlantWatch(kind: .toxicity, text: "Toxique pour les chats."),
            PlantWatch(kind: .other, text: "Essuyer les feuilles."),
            PlantWatch(kind: .temperature, text: "Jamais sous 12 °C."),
        ])
    }

    @Test func outOfRangeCountsAreClampedAndAnUnknownLightIsBright() throws {
        var odd = card
        odd["arrosages_mois_croissance"] = 90
        odd["arrosages_mois_repos"] = -2
        odd["lumiere"] = "nuit noire"
        let care = try PlantCareWriter.parseResponse(try envelope(odd))
        #expect(care.waterPerMonthGrowing == 30)
        #expect(care.waterPerMonthResting == 0)
        #expect(care.light == .bright)
    }

    @Test func anEmptyCardIsRefused() throws {
        #expect(throws: FlaunedexNetworkError.self) {
            try PlantCareWriter.parseResponse(try envelope(["quand_arroser": "", "emplacement": " "]))
        }
    }

    @Test func theCardRequestSendsThePhotoThenTheNameUnderASchema() throws {
        let input = PlantCareInput(frenchName: "Faux philodendron", scientificName: "Monstera deliciosa",
                                   family: "Araceae", photo: InlineImage(base64: "cGhvdG8="))
        let body = try object(PlantCareWriter.requestBody(input))
        let turn = try #require((body["contents"] as? [[String: Any]])?.first)
        let sent = parts(turn)
        #expect((sent.first?["inlineData"] as? [String: Any])?["data"] as? String == "cGhvdG8=")
        let text = try #require(sent.last?["text"] as? String)
        #expect(text.contains("Faux philodendron (Monstera deliciosa)"))
        #expect(text.contains("Famille : Araceae."))

        let config = try #require(body["generationConfig"] as? [String: Any])
        #expect(config["responseMimeType"] as? String == "application/json")
        let schema = try #require(config["responseSchema"] as? [String: Any])
        #expect(schema["propertyOrdering"] as? [String] == PlantCareWriter.propertyOrder)
        let properties = try #require(schema["properties"] as? [String: Any])
        let light = try #require(properties["lumiere"] as? [String: Any])
        #expect(light["enum"] as? [String] == ["soleil_direct", "lumineux", "mi_ombre", "ombre"])
    }

    @Test func theCardAsksForAFewSignsAndNoPreamble() {
        #expect(PlantCareWriter.systemPrompt.contains("deux ou trois signes"))
        #expect(PlantCareWriter.systemPrompt.contains("droit au but"))
    }

    @Test func theSummaryCarriesWaterAndLight() throws {
        let care = try PlantCareWriter.parseResponse(try envelope(card))
        #expect(care.summaryFR.contains("4 fois par mois au printemps et en été, 2 en automne et en hiver"))
        #expect(care.summaryFR.contains("Lumière : Lumineux, sans soleil direct."))
    }

    @Test func aCardSurvivesARoundTrip() throws {
        let care = try PlantCareWriter.parseResponse(try envelope(card))
        let decoded = try JSONDecoder().decode(PlantCare.self, from: JSONEncoder().encode(care))
        #expect(decoded == care)
    }

    // MARK: The conversation

    @Test func photosGoWithTheMessageTheyWereSentWith() throws {
        let earlier = ChatTurn(role: .user, text: "Et ça ?")
        let history = [
            ChatTurn(role: .user, text: "Combien d'eau ?"),
            ChatTurn(role: .model, text: "Un verre.", thoughtSignature: "c2ln"),
            earlier,
            ChatTurn(role: .model, text: "Une brûlure."),
        ]
        let care = try PlantCareWriter.parseResponse(try envelope(card))
        let body = try object(PlantChatService.requestBody(
            context: PlantChatContext(name: "Le monstera du salon", scientificName: "Monstera deliciosa", care: care),
            history: history,
            question: "Les feuilles jaunissent, pourquoi ?",
            plantPhoto: InlineImage(base64: "cGxhbnRl"),
            images: [earlier.id: [InlineImage(base64: "YnJ1bHVyZQ==")]],
            questionImages: [InlineImage(base64: "amF1bmU="), InlineImage(base64: "ZGV1eA==")]
        ))
        let turns = try #require(body["contents"] as? [[String: Any]])
        #expect(turns.map { $0["role"] as? String } == ["user", "model", "user", "model", "user"])

        func images(_ index: Int) -> [String] {
            parts(turns[index]).compactMap { ($0["inlineData"] as? [String: Any])?["data"] as? String }
        }
        // The briefing and the plant open the conversation.
        let opening = parts(turns[0])
        #expect((opening.first?["text"] as? String)?.contains("Le monstera du salon (Monstera deliciosa)") == true)
        #expect((opening.first?["text"] as? String)?.contains("4 fois par mois") == true)
        #expect(images(0) == ["cGxhbnRl"])
        #expect(images(1).isEmpty)
        #expect(images(2) == ["YnJ1bHVyZQ=="])
        #expect(images(4) == ["amF1bmU=", "ZGV1eA=="])
        // Each photo comes before the words that go with it.
        #expect(parts(turns[4]).last?["text"] as? String == "Les feuilles jaunissent, pourquoi ?")
        #expect(parts(turns[1]).first?["thoughtSignature"] as? String == "c2ln")
    }

    @Test func otherConversationsAreUnchanged() throws {
        let turns = GeminiConversation.contents(history: [ChatTurn(role: .user, text: "Bonjour")], question: "Ça va ?")
        let decoded = try #require(try JSONSerialization.jsonObject(with: JSONValue.array(turns).encoded()) as? [[String: Any]])
        #expect(decoded.allSatisfy { parts($0).count == 1 })
    }

    @Test func theGardenerLooksAtThePhotos() {
        #expect(PlantChatPrompt.systemPrompt.contains("ce que tu vois réellement sur les photos"))
    }

    @Test func aChatPhotoSurvivesARoundTrip() throws {
        let photo = ChatPhoto(messageID: UUID(), name: "photo.jpg")
        let decoded = try JSONDecoder().decode([ChatPhoto].self, from: JSONEncoder().encode([photo]))
        #expect(decoded == [photo])
    }
}
