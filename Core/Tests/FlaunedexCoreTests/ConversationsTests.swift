import Testing
import Foundation
@testable import FlaunedexCore

/// The Gemini 4 conversations: replies and their signatures, Apprendre's
/// teacher and the card written from kept passages, recipe proposals, and the
/// dictated recipe.
struct ConversationsTests {

    private func object(_ body: JSONValue) throws -> [String: Any] {
        try #require(try JSONSerialization.jsonObject(with: body.encoded()) as? [String: Any])
    }

    private func contents(_ body: JSONValue) throws -> [[String: Any]] {
        try #require(try object(body)["contents"] as? [[String: Any]])
    }

    private func parts(_ content: [String: Any]) -> [[String: Any]] {
        (content["parts"] as? [[String: Any]]) ?? []
    }

    /// A Gemini envelope around `text`, as the API returns it.
    private func envelope(_ text: String, signature: String? = nil) throws -> Data {
        var part: [String: Any] = ["text": text]
        if let signature { part["thoughtSignature"] = signature }
        return try JSONSerialization.data(withJSONObject: ["candidates": [["content": ["parts": [part]]]]])
    }

    private func json(_ object: Any) throws -> String {
        String(decoding: try JSONSerialization.data(withJSONObject: object), as: UTF8.self)
    }

    // MARK: Replies and signatures

    @Test func aReplyKeepsItsSignature() throws {
        let reply = try GeminiReply.parse(try envelope("  Bonjour. ", signature: "c2ln"))
        #expect(reply == GeminiReply(text: "Bonjour.", thoughtSignature: "c2ln"))
        #expect(ChatTurn(reply: reply).role == .model)
    }

    @Test func aModelTurnGoesBackWithItsSignature() throws {
        let history = [
            ChatTurn(role: .user, text: "Qu'est-ce que la sérendipité ?"),
            ChatTurn(role: .model, text: "Un heureux hasard.", thoughtSignature: "c2ln"),
        ]
        let turns = try contents(KnowledgeChatService.requestBody(history: history, question: "D'où vient le mot ?"))
        #expect(turns.map { $0["role"] as? String } == ["user", "model", "user"])
        #expect(parts(turns[1]).first?["thoughtSignature"] as? String == "c2ln")
        #expect(parts(turns[0]).first?["thoughtSignature"] == nil)
        #expect(parts(turns[2]).first?["text"] as? String == "D'où vient le mot ?")
    }

    @Test func aTurnSavedBeforeSignaturesStillDecodes() throws {
        let old = Data(#"[{"id":"6F9619FF-8B86-D011-B42D-00C04FC964FF","role":"model","text":"Oui","date":0}]"#.utf8)
        let turns = try JSONDecoder().decode([ChatTurn].self, from: old)
        #expect(turns.first?.thoughtSignature == nil)
    }

    // MARK: Apprendre

    @Test func theTeacherGivesEtymologyForWords() {
        #expect(KnowledgeChatPrompt.systemPrompt.contains("Étymologie :"))
    }

    @Test func theCardIsWrittenFromThePassagesByTarget() throws {
        let input = KnowledgeCardInput(
            subject: "sérendipité",
            conversation: [ChatTurn(role: .user, text: "sérendipité ?"), ChatTurn(role: .model, text: "Un heureux hasard.")],
            passages: [
                KnowledgePassage(text: "un heureux hasard", target: .card, messageID: nil),
                KnowledgePassage(text: "Horace Walpole, 1754", target: .answer, messageID: nil),
            ],
            categories: ["Langues", "Divers"]
        )
        let instruction = KnowledgeCardWriter.userInstruction(input)
        #expect(instruction.contains("FICHE : « un heureux hasard »"))
        #expect(instruction.contains("RÉPONSE : « Horace Walpole, 1754 »"))
        #expect(instruction.contains("Professeur : Un heureux hasard."))

        let body = try object(KnowledgeCardWriter.requestBody(input))
        let config = try #require(body["generationConfig"] as? [String: Any])
        let schema = try #require(config["responseSchema"] as? [String: Any])
        let properties = try #require(schema["properties"] as? [String: Any])
        let category = try #require(properties["rubrique"] as? [String: Any])
        #expect(category["enum"] as? [String] == ["Langues", "Divers"])
    }

    @Test func theWriterAsksForTheMainIdeaAndAddsNothing() {
        #expect(KnowledgeCardWriter.systemPrompt.contains("sur l'idée principale et jamais sur un détail"))
        #expect(KnowledgeCardWriter.systemPrompt.contains("N'ajoute AUCUNE information"))
    }

    @Test func aWrittenCardIsRead() throws {
        let payload = try json([
            "titre": "Sérendipité", "rubrique": "Langues", "etymologie": NSNull(),
            "fiche": " Un heureux hasard. ", "question": "Que désigne la sérendipité ?", "reponse": "",
        ])
        let card = try KnowledgeCardWriter.parseResponse(try envelope(payload))
        #expect(card == KnowledgeCardOutput(title: "Sérendipité", category: "Langues", etymologyFR: nil,
                                            textFR: "Un heureux hasard.",
                                            questionFR: "Que désigne la sérendipité ?", answerFR: nil))
    }

    @Test func aLongConversationIsCutToItsEnd() {
        let long = String(repeating: "a", count: KnowledgeCardWriter.conversationLimit + 500)
        let input = KnowledgeCardInput(subject: "x", conversation: [ChatTurn(role: .model, text: long)],
                                       passages: [], categories: [])
        #expect(KnowledgeCardWriter.userInstruction(input).count < KnowledgeCardWriter.conversationLimit + 400)
    }

    // MARK: Recipe proposals

    @Test func anOpenRequestMayComeBackAsProposals() throws {
        let body = try object(RecipeGenerationService.requestBody(
            request: RecipeRequest(query: "6 alternatives de sandwich végétarien"), allowsProposals: true))
        let config = try #require(body["generationConfig"] as? [String: Any])
        let schema = try #require(config["responseSchema"] as? [String: Any])
        #expect(schema["propertyOrdering"] as? [String] == ["mode", "propositions", "recette"])
        let turn = try #require(try contents(RecipeGenerationService.requestBody(
            request: RecipeRequest(query: "x"), allowsProposals: true)).first)
        #expect((parts(turn).first?["text"] as? String)?.contains("exactement ce nombre") == true)
    }

    @Test func aPlainRequestStillAsksForOneRecipe() throws {
        let body = try object(RecipeGenerationService.requestBody(request: RecipeRequest(query: "tarte Tatin")))
        let config = try #require(body["generationConfig"] as? [String: Any])
        let schema = try #require(config["responseSchema"] as? [String: Any])
        #expect((schema["propertyOrdering"] as? [String])?.first == "title")
    }

    @Test func proposalsAreRead() throws {
        let payload = try json([
            "mode": "propositions",
            "propositions": [
                ["titre": "Sandwich halloumi grillé", "description": "Salé et fondant.", "minutes": 15],
                ["titre": " ", "description": "sans titre", "minutes": NSNull()],
                ["titre": "Banh mi au tofu", "description": "Croquant et acidulé.", "minutes": NSNull()],
            ],
            "recette": NSNull(),
        ])
        let answer = try RecipeGenerationService.parseAnswer(try envelope(payload))
        #expect(answer == .proposals([
            RecipeProposal(title: "Sandwich halloumi grillé", pitch: "Salé et fondant.", minutes: 15),
            RecipeProposal(title: "Banh mi au tofu", pitch: "Croquant et acidulé.", minutes: nil),
        ]))
    }

    @Test func aPreciseDishComesBackAsARecipe() throws {
        let payload = try json([
            "mode": "recette", "propositions": NSNull(),
            "recette": ["title": "Tarte Tatin", "servings": 6, "ingredients": [], "steps": []],
        ])
        guard case .recipe(let draft) = try RecipeGenerationService.parseAnswer(try envelope(payload)) else {
            Issue.record("expected a recipe")
            return
        }
        #expect(draft.title == "Tarte Tatin")
    }

    // MARK: Dictation

    @Test func thePromptTellsIngredientsFromSteps() {
        let prompt = RecipeDictation.systemPrompt
        #expect(prompt.contains("ingrédients : moutarde, crème fraîche, parmesan, riz"))
        #expect(prompt.contains("« Première étape »"))
        #expect(prompt.contains("« tu prends… »"))
        #expect(prompt.contains("Pose une question SEULEMENT"))
    }

    @Test func theRecordingIsSentWithWhatCameBefore() throws {
        let previous = [DictationExchange(said: "Un risotto au parmesan.", questions: ["Combien de riz ?"])]
        let body = RecipeDictation.requestBody(previous: previous, message: .audio(base64: "AAAA", mimeType: "audio/m4a"))
        let turn = try #require(try contents(body).first)
        let sent = parts(turn)
        #expect((sent.first?["text"] as? String)?.contains("Toi : Combien de riz ?") == true)
        let audio = try #require(sent.last?["inlineData"] as? [String: Any])
        #expect(audio["mimeType"] as? String == "audio/m4a")
    }

    @Test func questionsComeBeforeARecipe() throws {
        let payload = try json([
            "transcription": "Un risotto.", "questions": ["Combien de riz as-tu mis ?"],
            "recette": ["title": "Risotto", "servings": 4, "ingredients": [], "steps": []],
        ])
        let result = try RecipeDictation.parseResponse(try envelope(payload))
        #expect(result.questions == ["Combien de riz as-tu mis ?"])
        #expect(result.recipe == nil)
        #expect(result.transcription == "Un risotto.")
    }

    @Test func aCompleteDictationGivesTheRecipe() throws {
        let payload = try json([
            "transcription": "300 grammes de riz.", "questions": [],
            "recette": [
                "title": "Risotto au parmesan", "servings": 4,
                "ingredients": [["quantity": 300, "unit": "g", "name": "riz", "note": NSNull()]],
                "steps": [["text": "Nacrer le riz.", "minutes": NSNull()]],
            ],
        ])
        let result = try RecipeDictation.parseResponse(try envelope(payload))
        #expect(result.questions.isEmpty)
        #expect(result.recipe?.title == "Risotto au parmesan")
        #expect(result.recipe?.ingredients.first?.name == "riz")
    }

    @Test func anEmptyDictationAnswerIsAnError() throws {
        let payload = try json(["transcription": "", "questions": [], "recette": NSNull()])
        #expect(throws: FlaunedexNetworkError.self) {
            _ = try RecipeDictation.parseResponse(try envelope(payload))
        }
    }
}
