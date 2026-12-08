import Foundation
import SwiftData
import Observation
import FlaunedexCore

/// The plants at home. A photo goes through the scan queue like any capture,
/// so the plant lands in the collection; once it is identified, its care card
/// is written. Questions about it go to Gemini with its photo, its card, and
/// the photos sent along the way.
@MainActor
@Observable
final class HousePlantStore {
    private let context: ModelContext
    private let keys: APIKeys
    private let careService = PlantCareService()
    private let chatService = PlantChatService()
    /// The plants' photos and those sent in their conversations: small,
    /// upright copies with no GPS, ready to send as they are.
    private let photos = PhotoStore(folder: "Plants")
    private let captures = PhotoStore()

    /// A message on its way: its words and the photos already saved for it.
    struct Outgoing: Equatable {
        var text: String
        var photoNames: [String]
    }

    /// Plants whose card is being written.
    var writing: Set<UUID> = []
    var careErrors: [UUID: String] = [:]
    /// The message in flight for a plant, shown while the answer is written.
    var pending: [UUID: Outgoing] = [:]
    var chatErrors: [UUID: String] = [:]
    /// The message that failed, so it can be sent again as it was.
    var failed: [UUID: Outgoing] = [:]

    /// Photos of earlier messages sent again with a question, newest first:
    /// enough to compare, without paying for the whole album each time.
    static let historyPhotoLimit = 4

    init(context: ModelContext, keys: APIKeys) {
        self.context = context
        self.keys = keys
    }

    var hasGeminiKey: Bool { keys.hasGeminiKey }

    // MARK: Plants

    /// A plant made of a capture just queued. The photo is copied, so the
    /// plant keeps it even if the sighting is removed from the journal.
    @discardableResult
    func add(from sighting: Sighting) -> HousePlant {
        let plant = HousePlant(sightingID: sighting.id, photoRelativePath: "")
        if let data = captures.load(sighting.photoRelativePath).flatMap({ UploadImage.prepare($0) }),
           let name = try? photos.save(data, id: plant.id) {
            plant.photoRelativePath = name
        }
        context.insert(plant)
        save()
        return plant
    }

    func sighting(of plant: HousePlant) -> Sighting? {
        guard let id = plant.sightingID else { return nil }
        return try? context.fetch(FetchDescriptor<Sighting>(predicate: #Predicate { $0.id == id })).first
    }

    func species(of plant: HousePlant) -> Species? {
        if let species = sighting(of: plant)?.species { return species }
        guard let key = plant.speciesKey else { return nil }
        return try? context.fetch(FetchDescriptor<Species>(predicate: #Predicate { $0.gbifKey == key })).first
    }

    func rename(_ plant: HousePlant, to name: String) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        plant.nickname = trimmed.isEmpty ? nil : trimmed
        save()
    }

    /// Remove the plant and its photos. Its sighting stays in the journal.
    func delete(_ plant: HousePlant) {
        photos.delete(plant.photoRelativePath)
        plant.chatPhotos.forEach { photos.delete($0.name) }
        failed[plant.id]?.photoNames.forEach { photos.delete($0) }
        failed[plant.id] = nil
        context.delete(plant)
        save()
    }

    func photoURL(_ name: String) -> URL? {
        name.isEmpty ? nil : photos.url(for: name)
    }

    // MARK: Where a plant is at

    enum Stage: Equatable {
        case identifying
        /// The identification is unsure or failed: settled in the analysis.
        case toCheck
        /// The photo turned out to be an animal or a mushroom.
        case notAPlant
        case writing
        case careFailed(String)
        case ready
    }

    func stage(of plant: HousePlant) -> Stage {
        if plant.care != nil { return .ready }
        if writing.contains(plant.id) { return .writing }
        if let error = careErrors[plant.id] { return .careFailed(error) }
        guard let sighting = sighting(of: plant) else {
            return plant.speciesKey == nil ? .toCheck : .writing
        }
        switch sighting.status {
        case .pendingIdentification, .pendingGeocoding:
            return .identifying
        case .needsReview, .failed:
            return .toCheck
        case .complete:
            guard let species = sighting.species else { return .toCheck }
            return species.realm == .plant ? .writing : .notAPlant
        }
    }

    /// Once the plant is identified, take its names and write its card. Safe
    /// to call as often as the screen likes.
    func refresh(_ plant: HousePlant) async {
        guard let sighting = sighting(of: plant), sighting.status == .complete,
              let species = sighting.species else { return }
        if plant.speciesKey != species.gbifKey {
            plant.speciesKey = species.gbifKey
            plant.scientificName = species.scientificName
            plant.frenchName = species.frenchName
            save()
        }
        guard species.realm == .plant, plant.care == nil, careErrors[plant.id] == nil else { return }
        await writeCare(for: plant)
    }

    func refresh(_ plants: [HousePlant]) async {
        for plant in plants { await refresh(plant) }
    }

    /// Write, or write again, the plant's card.
    func writeCare(for plant: HousePlant) async {
        guard !writing.contains(plant.id), let name = plant.scientificName else { return }
        guard keys.hasGeminiKey else {
            careErrors[plant.id] = "Clé Gemini : Réglages."
            return
        }
        careErrors[plant.id] = nil
        writing.insert(plant.id)
        defer { writing.remove(plant.id) }

        let photo = photos.load(plant.photoRelativePath).map { InlineImage(base64: $0.base64EncodedString()) }
        let input = PlantCareInput(frenchName: plant.frenchName, scientificName: name,
                                   family: species(of: plant)?.family, photo: photo)
        do {
            plant.care = try await careService.write(input, apiKey: keys.geminiKey)
            save()
        } catch {
            careErrors[plant.id] = Self.frenchMessage(for: error)
        }
    }

    // MARK: Conversation

    /// Ask about the plant, with photos taken or picked for the question.
    func ask(_ question: String, photos images: [Data], about plant: HousePlant) async {
        var names: [String] = []
        for data in images {
            guard let prepared = UploadImage.prepare(data),
                  let name = try? photos.save(prepared, id: UUID()) else { continue }
            names.append(name)
        }
        await send(Outgoing(text: question, photoNames: names), about: plant)
    }

    /// Send a message whose photos are already saved. The question and its
    /// answer are kept only once the answer has arrived, so the conversation
    /// never ends on an unanswered question.
    func send(_ outgoing: Outgoing, about plant: HousePlant) async {
        var message = outgoing
        message.text = message.text.trimmingCharacters(in: .whitespacesAndNewlines)
        if message.text.isEmpty {
            guard !message.photoNames.isEmpty else { return }
            message.text = message.photoNames.count > 1 ? "Que vois-tu sur ces photos ?" : "Que vois-tu sur cette photo ?"
        }
        guard pending[plant.id] == nil else { return }
        guard keys.hasGeminiKey else {
            chatErrors[plant.id] = "Ajoutez votre clé Gemini dans Réglages."
            return
        }
        // A failed message given up for a new one leaves no photo behind.
        if let abandoned = failed[plant.id], abandoned != outgoing {
            abandoned.photoNames.filter { !message.photoNames.contains($0) }.forEach { photos.delete($0) }
        }
        chatErrors[plant.id] = nil
        failed[plant.id] = nil
        pending[plant.id] = message
        defer { pending[plant.id] = nil }

        let turn = ChatTurn(role: .user, text: message.text)
        let context = PlantChatContext(name: plant.displayName, scientificName: plant.scientificName ?? "",
                                       care: plant.care)
        do {
            let reply = try await chatService.ask(
                context: context,
                history: plant.chat,
                question: message.text,
                plantPhoto: inline(plant.photoRelativePath),
                images: historyImages(of: plant),
                questionImages: message.photoNames.compactMap { inline($0) },
                apiKey: keys.geminiKey
            )
            plant.chat.append(turn)
            plant.chat.append(ChatTurn(reply: reply))
            plant.chatPhotos += message.photoNames.map { ChatPhoto(messageID: turn.id, name: $0) }
            save()
        } catch {
            chatErrors[plant.id] = SpeciesChatStore.frenchMessage(for: error)
            failed[plant.id] = message
        }
    }

    /// Start the conversation over, photos included. The card stays.
    func clearConversation(of plant: HousePlant) {
        plant.chatPhotos.forEach { photos.delete($0.name) }
        plant.chatPhotos = []
        plant.chat = []
        save()
    }

    private func inline(_ name: String) -> InlineImage? {
        photos.load(name).map { InlineImage(base64: $0.base64EncodedString()) }
    }

    /// The latest photos of earlier messages, by the message they went with.
    private func historyImages(of plant: HousePlant) -> [UUID: [InlineImage]] {
        var images: [UUID: [InlineImage]] = [:]
        for photo in plant.chatPhotos.suffix(Self.historyPhotoLimit) {
            if let image = inline(photo.name) {
                images[photo.messageID, default: []].append(image)
            }
        }
        return images
    }

    private func save() {
        try? context.save()
    }

    static func frenchMessage(for error: Error) -> String {
        if let network = error as? FlaunedexNetworkError, case .decoding = network {
            return "La fiche reçue était illisible. Réessayez."
        }
        return SpeciesChatStore.frenchMessage(for: error)
    }
}
