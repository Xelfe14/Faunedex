#if DEBUG
import Foundation
import SwiftData
import UIKit
import FlaunedexCore

/// Debug-only demo content so the app can be explored (and screenshotted)
/// without an API key or a walk outside. Launch with `-seedSampleData` — the
/// scheme's Run action passes it in Debug builds.
///
/// The species below are real, with real Wikimedia images and French Wikipedia
/// links; the two plants are the ones from the original design brief.
enum SampleData {

    static var isRequested: Bool {
        CommandLine.arguments.contains("-seedSampleData")
    }

    static func seed(into context: ModelContext) {
        // Only seed an empty store, so a real collection is never polluted.
        let existing = (try? context.fetch(FetchDescriptor<Species>())) ?? []
        guard existing.isEmpty else { return }

        for (index, spec) in specs.enumerated() {
            let species = Species(gbifKey: spec.gbifKey,
                                  scientificName: spec.scientificName,
                                  realm: spec.realm)
            species.dexNumber = index + 1
            species.frenchName = spec.frenchName
            species.englishName = spec.englishName
            species.family = spec.family
            species.animalGroupRaw = spec.animalGroup?.rawValue
            species.rangeCountries = spec.range
            species.nativeCountries = spec.range
            species.conservationGlobal = spec.conservation
            species.referenceImageURLString = spec.imageURL
            species.referenceThumbURLString = spec.imageURL
            species.imageArtist = "Wikimedia Commons"
            species.imageLicenseShort = "CC BY-SA"
            species.wikipediaURLString = spec.wikipediaURL
            species.wikipediaTitle = spec.frenchName
            species.specificiteFR = spec.specificite
            species.funFactFR = spec.funFact
            species.seasonMonths = spec.months
            species.toxicityDangerFR = spec.toxicity
            species.enrichmentStatus = .complete
            species.firstUnlockedAt = Date().addingTimeInterval(-Double(index) * 86_400)
            if spec.scientificName == "Vulpes vulpes" {
                // A conversation, with one passage kept on the card.
                let answer = ChatTurn(role: .model, text: "Oui. Le renard roux s'est très bien adapté aux villes : il vit à Londres, à Zurich ou en banlieue parisienne, où il profite des jardins, des friches et des déchets. Il y reste surtout actif la nuit, mais là où il n'est pas dérangé, on le croise aussi en plein jour.")
                species.chat = [
                    ChatTurn(role: .user, text: "Est-ce qu'on peut le croiser en ville ?"),
                    answer,
                ]
                species.highlights = [
                    SpeciesHighlight(text: "Le renard roux s'est très bien adapté aux villes", messageID: answer.id),
                ]
            }
            context.insert(species)

            for (offset, place) in spec.places.enumerated() {
                let sighting = Sighting(
                    photoRelativePath: "",
                    latitude: place.lat, longitude: place.lon,
                    horizontalAccuracy: 12,
                    capturedAt: Date().addingTimeInterval(-Double(index * 2 + offset) * 86_400)
                )
                sighting.countryISO = place.country
                sighting.speciesKey = spec.gbifKey
                sighting.species = species
                sighting.status = .complete
                context.insert(sighting)
            }

            // One photo the GPS missed, so the map's "sans position" path
            // has something to show.
            if index == 0 {
                let missed = Sighting(photoRelativePath: "", latitude: 0, longitude: 0,
                                      horizontalAccuracy: -1,
                                      capturedAt: Date().addingTimeInterval(-3_600))
                missed.speciesKey = spec.gbifKey
                missed.species = species
                missed.status = .complete
                context.insert(missed)
            }
        }
        seedRecipes(into: context)
        seedKnowledge(into: context)
        // The plants at home point to species inserted above.
        try? context.save()
        seedHousePlants(into: context)
        try? context.save()
    }

    /// Three real recipes with real Wikimedia photographs, so the cooking
    /// section can be explored (and screenshotted) without an API key. The
    /// first is deliberately marked as edited and carries a cook's note, since
    /// that is the state most recipes end up in.
    static func seedRecipes(into context: ModelContext) {
        let existing = (try? context.fetch(FetchDescriptor<Recipe>())) ?? []
        guard existing.isEmpty else { return }

        for (index, spec) in recipeSpecs.enumerated() {
            let recipe = Recipe(title: spec.title, source: spec.source)
            recipe.summaryFR = spec.summary
            recipe.servings = spec.servings
            recipe.prepMinutes = spec.prep
            recipe.cookMinutes = spec.cook
            recipe.difficulty = spec.difficulty
            recipe.course = spec.course
            recipe.cuisine = spec.cuisine
            recipe.ingredients = spec.ingredients
            recipe.steps = spec.steps
            recipe.chefTipFR = spec.tip
            recipe.allergens = spec.allergens
            recipe.tags = spec.tags
            recipe.notes = spec.notes
            recipe.isFavorite = spec.favorite
            recipe.timesCooked = spec.timesCooked
            recipe.sortIndex = index
            recipe.photoQuery = spec.title
            recipe.imageURLString = spec.imageURL
            recipe.thumbURLString = spec.imageURL
            recipe.imageArtist = spec.artist
            recipe.imageLicenseShort = "CC BY-SA 4.0"
            recipe.articleURLString = spec.articleURL
            recipe.originalPrompt = spec.prompt
            recipe.createdAt = Date().addingTimeInterval(-Double(index) * 172_800)
            context.insert(recipe)
        }
    }

    /// Four knowledge cards at different points of the review cycle (new, due,
    /// learned, well known), so Savoirs and Réviser have something to show.
    /// The last one is written by hand and ties back to a sample plant.
    static func seedKnowledge(into context: ModelContext) {
        let existing = (try? context.fetch(FetchDescriptor<KnowledgeCard>())) ?? []
        guard existing.isEmpty else { return }

        let now = Date()
        let day: TimeInterval = 86_400
        for (index, spec) in knowledgeSpecs.enumerated() {
            let card = KnowledgeCard(title: spec.draft.title, source: spec.source)
            card.apply(spec.draft)
            card.categoryKey = KnowledgeTheme.resolve(spec.draft.category).rawValue
            card.notes = spec.notes
            card.isFavorite = spec.favorite
            card.imageURLString = spec.imageURL
            card.thumbURLString = spec.imageURL
            if spec.imageURL != nil {
                card.imageArtist = "Wikimedia Commons"
                card.imageLicenseShort = "CC BY-SA"
            }
            card.articleURLString = spec.articleURL
            card.originalPrompt = spec.source == .manual ? nil : spec.draft.title.lowercased()
            card.createdAt = now.addingTimeInterval(-Double(index + 1) * 3 * day)
            if spec.box > 0 || spec.reviews > 0 {
                card.review = ReviewState(
                    box: spec.box,
                    dueAt: ReviewScheduler.dueDate(inDays: spec.dueInDays, from: now),
                    reviewCount: spec.reviews,
                    lapseCount: spec.lapses,
                    lastReviewedAt: now.addingTimeInterval(-day)
                )
            }
            if index == 0 { giveConversation(to: card) }
            context.insert(card)
        }
    }

    /// The first card as Apprendre makes them now: a conversation, the
    /// passages kept from it, and the text and flashcard written from those.
    private static func giveConversation(to card: KnowledgeCard) {
        let first = ChatTurn(role: .model, text: """
        La photosynthèse permet aux plantes de fabriquer leur propre matière à partir de lumière, d'eau et de dioxyde de carbone.

        Elle a lieu dans les chloroplastes des feuilles, grâce à un pigment vert, la chlorophylle, qui capte l'énergie de la lumière. Cette énergie sert à assembler le dioxyde de carbone de l'air et l'eau puisée par les racines en sucres, qui nourrissent la plante.

        Presque toute la chaîne alimentaire terrestre repose sur ce mécanisme.
        """)
        let second = ChatTurn(role: .model, text: """
        Il vient de l'eau, et non du dioxyde de carbone. Dans les chloroplastes, l'énergie de la lumière sert à casser des molécules d'eau : leur hydrogène entre dans la fabrication des sucres, et leur oxygène est rejeté dans l'air.

        On l'a montré au début des années 1940 en marquant l'oxygène de l'eau avec un isotope lourd : on le retrouve dans le dioxygène libéré.
        """)
        card.chat = [
            ChatTurn(role: .user, text: "Comment fonctionne la photosynthèse ?"),
            first,
            ChatTurn(role: .user, text: "D'où vient l'oxygène qu'elles rejettent ?"),
            second,
        ]
        card.passages = [
            KnowledgePassage(text: "Elle a lieu dans les chloroplastes des feuilles, grâce à un pigment vert, la chlorophylle, qui capte l'énergie de la lumière.",
                             target: .card, messageID: first.id),
            KnowledgePassage(text: "Presque toute la chaîne alimentaire terrestre repose sur ce mécanisme.",
                             target: .card, messageID: first.id),
            KnowledgePassage(text: "Il vient de l'eau, et non du dioxyde de carbone.", target: .question, messageID: second.id),
            KnowledgePassage(text: "l'énergie de la lumière sert à casser des molécules d'eau", target: .answer,
                             messageID: second.id),
        ]
        card.summaryFR = nil
        card.keyPoints = []
        card.funFactFR = nil
    }

    private struct KnowledgeSpec {
        let draft: KnowledgeDraft
        let source: KnowledgeCard.Source
        let box: Int
        let dueInDays: Int
        let reviews: Int
        let lapses: Int
        let favorite: Bool
        let notes: String?
        let imageURL: String?
        let articleURL: String
    }

    private static let knowledgeSpecs: [KnowledgeSpec] = [
        KnowledgeSpec(
            draft: KnowledgeDraft(
                title: "Photosynthèse",
                category: "Sciences",
                summaryFR: "Les plantes fabriquent leur propre matière à partir de lumière, d'eau et de dioxyde de carbone, en rejetant du dioxygène.",
                etymologyFR: "Du grec phôs, phôtos, « lumière », et sunthesis, « action de mettre ensemble, composition ». Le mot apparaît à la fin du XIXe siècle pour nommer l'assemblage de matière organique à l'aide de la lumière.",
                bodyFR: "La photosynthèse a lieu dans les chloroplastes des feuilles, grâce à un pigment vert, la chlorophylle, qui capte l'énergie de la lumière. Cette énergie sert à assembler le dioxyde de carbone de l'air et l'eau puisée par les racines en sucres, qui nourrissent la plante et forment son bois, ses feuilles et ses fruits.\n\nLe dioxygène rejeté vient de l'eau, et non du CO₂ : c'est en cassant des molécules d'eau que la plante libère l'oxygène que nous respirons. Presque toute la chaîne alimentaire terrestre repose sur ce mécanisme.",
                keyPointsFR: [
                    "Elle a lieu dans les chloroplastes, grâce à la chlorophylle.",
                    "Entrées : lumière, eau et CO₂ ; sorties : sucres et dioxygène.",
                    "L'oxygène libéré provient de l'eau.",
                ],
                questionFR: "D'où vient le dioxygène libéré par la photosynthèse ?",
                answerFR: "De l'eau : la plante casse des molécules d'eau et rejette leur oxygène.",
                funFactFR: "Le phytoplancton des océans assure à lui seul environ la moitié de la photosynthèse de la planète.",
                wikipediaQuery: "Photosynthèse",
                tags: ["biologie", "plantes"]
            ),
            source: .gemini, box: 0, dueInDays: 0, reviews: 0, lapses: 0, favorite: false, notes: nil,
            imageURL: "https://upload.wikimedia.org/wikipedia/commons/thumb/e/e7/Photosynth%C3%A8se_fr.svg/500px-Photosynth%C3%A8se_fr.svg.png",
            articleURL: "https://fr.wikipedia.org/wiki/Photosynth%C3%A8se"
        ),
        KnowledgeSpec(
            draft: KnowledgeDraft(
                title: "Bataille de Marignan",
                category: "Histoire",
                summaryFR: "En septembre 1515, François Ier bat les mercenaires suisses près de Milan et s'empare du duché.",
                bodyFR: "La bataille se déroule les 13 et 14 septembre 1515 à Marignan, aujourd'hui Melegnano, au sud-est de Milan. Le jeune roi François Ier, monté sur le trône quelques mois plus tôt, y affronte les Suisses qui défendent le duché de Milan pour le compte des Sforza.\n\nL'artillerie française et l'arrivée des alliés vénitiens le second jour décident de la victoire. Elle ouvre le Milanais à la France et conduit en 1516 à la « paix perpétuelle » avec les cantons suisses, qui fourniront ensuite des soldats aux rois de France.",
                keyPointsFR: [
                    "13 et 14 septembre 1515, à Marignan (Melegnano), près de Milan.",
                    "Victoire de François Ier contre les Suisses.",
                    "Elle mène à la paix perpétuelle de 1516 avec les cantons suisses.",
                ],
                questionFR: "Quelle année retenir pour Marignan, et contre qui François Ier s'y bat-il ?",
                answerFR: "1515 : il y bat les mercenaires suisses qui défendent Milan.",
                funFactFR: "Selon la tradition, François Ier se serait fait adouber chevalier sur le champ de bataille par Bayard, le « chevalier sans peur et sans reproche ».",
                wikipediaQuery: "Bataille de Marignan",
                tags: ["Renaissance", "France"]
            ),
            source: .gemini, box: 2, dueInDays: -1, reviews: 2, lapses: 0, favorite: true, notes: nil,
            imageURL: nil,
            articleURL: "https://fr.wikipedia.org/wiki/Bataille_de_Marignan"
        ),
        KnowledgeSpec(
            draft: KnowledgeDraft(
                title: "Pourquoi le ciel est bleu",
                category: "Sciences",
                summaryFR: "Les molécules de l'air diffusent bien plus la lumière bleue du Soleil que la rouge : le bleu nous arrive de tout le ciel.",
                bodyFR: "La lumière du Soleil contient toutes les couleurs. En traversant l'atmosphère, elle rencontre des molécules d'azote et d'oxygène bien plus petites que sa longueur d'onde, qui la dévient dans toutes les directions : c'est la diffusion Rayleigh. Elle est d'autant plus forte que la longueur d'onde est courte, si bien que le bleu est diffusé plusieurs fois plus que le rouge.\n\nAu coucher du soleil, la lumière traverse une épaisseur d'air bien plus grande. Le bleu a été dispersé en chemin, et ce sont l'orangé et le rouge qui nous parviennent directement.",
                keyPointsFR: [
                    "La diffusion Rayleigh dévie surtout les courtes longueurs d'onde.",
                    "Le bleu est diffusé plusieurs fois plus que le rouge.",
                    "Au couchant, le long trajet dans l'air ne laisse passer que l'orangé et le rouge.",
                ],
                questionFR: "Pourquoi le ciel devient-il rouge au coucher du soleil ?",
                answerFR: "La lumière traverse beaucoup plus d'air : le bleu est dispersé en chemin et seuls l'orangé et le rouge arrivent directement.",
                funFactFR: "Le violet est diffusé plus encore que le bleu, mais le Soleil en émet moins et notre œil y est peu sensible : nous voyons donc le ciel bleu.",
                wikipediaQuery: "Diffusion Rayleigh",
                tags: ["physique", "lumière"]
            ),
            source: .gemini, box: 1, dueInDays: 1, reviews: 1, lapses: 0, favorite: false, notes: nil,
            imageURL: nil,
            articleURL: "https://fr.wikipedia.org/wiki/Diffusion_Rayleigh"
        ),
        KnowledgeSpec(
            draft: KnowledgeDraft(
                title: "Théorie des signatures",
                category: "Santé",
                summaryFR: "Croyance ancienne selon laquelle la forme d'une plante indique l'organe qu'elle soigne.",
                bodyFR: "Répandue en Europe du Moyen Âge à la Renaissance, et défendue au XVIe siècle par Paracelse, elle voulait que la nature « signe » ses remèdes : une plante ressemblant à un organe devait le guérir.\n\nL'hépatique, dont la feuille à trois lobes rappelle un foie, passait ainsi pour soigner les maladies du foie. Aucune de ces correspondances n'a résisté à l'examen, mais bien des noms de plantes en gardent la trace.",
                keyPointsFR: [
                    "La forme d'une plante était censée révéler son usage médical.",
                    "Défendue notamment par Paracelse au XVIe siècle.",
                    "L'hépatique doit son nom à sa feuille en forme de foie.",
                ],
                questionFR: "Pourquoi l'hépatique s'appelle-t-elle ainsi ?",
                answerFR: "Sa feuille à trois lobes rappelle un foie : selon la théorie des signatures, elle devait soigner le foie.",
                tags: ["plantes", "médecine"]
            ),
            source: .manual, box: 3, dueInDays: 6, reviews: 4, lapses: 1, favorite: false,
            notes: "Repérée en mars près de Chamonix : voir l'Hépatique dans Flore.",
            imageURL: "https://upload.wikimedia.org/wikipedia/commons/thumb/9/9b/Hepatica_nobilis_plant.JPG/500px-Hepatica_nobilis_plant.JPG",
            articleURL: "https://fr.wikipedia.org/wiki/Th%C3%A9orie_des_signatures"
        ),
    ]

    private struct RecipeSpec {
        let title: String
        let summary: String
        let servings: Int
        let prep: Int
        let cook: Int
        let difficulty: RecipeDifficulty
        let course: RecipeCourse
        let cuisine: String
        let ingredients: [RecipeIngredient]
        let steps: [RecipeStep]
        let tip: String
        let allergens: [String]
        let tags: [String]
        let notes: String?
        let favorite: Bool
        let timesCooked: Int
        let source: Recipe.Source
        let imageURL: String
        let artist: String
        let articleURL: String
        let prompt: String
    }

    private static let recipeSpecs: [RecipeSpec] = [
        RecipeSpec(
            title: "Tarte Tatin",
            summary: "Une tarte renversée aux pommes caramélisées, servie tiède.",
            servings: 6, prep: 30, cook: 45,
            difficulty: .moyen, course: .dessert, cuisine: "française",
            ingredients: [
                RecipeIngredient(quantity: 8, name: "pommes", note: "Reine des reinettes"),
                RecipeIngredient(quantity: 150, unit: .gram, name: "sucre"),
                RecipeIngredient(quantity: 100, unit: .gram, name: "beurre demi-sel"),
                RecipeIngredient(quantity: 1, name: "pâte feuilletée"),
                RecipeIngredient(quantity: 1, unit: .tablespoon, name: "eau"),
            ],
            steps: [
                RecipeStep(text: "Préchauffer le four à 180 °C."),
                RecipeStep(text: "Éplucher les pommes, les couper en quartiers et retirer les cœurs."),
                RecipeStep(text: "Faire un caramel à sec avec le sucre et l'eau, jusqu'à une couleur ambrée."),
                RecipeStep(text: "Hors du feu, ajouter le beurre en morceaux et mélanger."),
                RecipeStep(text: "Ranger les quartiers de pommes serrés sur le caramel, bombé vers le bas."),
                RecipeStep(text: "Recouvrir de pâte, rentrer les bords, piquer, puis enfourner.", minutes: 45),
                RecipeStep(text: "Laisser tiédir avant de démouler d'un geste franc.", minutes: 10),
            ],
            tip: "Attendre que le caramel prenne une vraie couleur ambrée avant d'ajouter le beurre : trop clair, il sera fade, et la tarte n'aura pas son amertume.",
            allergens: ["gluten", "lait"],
            tags: ["classique", "de saison", "dessert"],
            notes: "Testé avec des poires : bon aussi, mais il faut réduire la cuisson de 10 minutes.\nLe moule en fonte donne un bien meilleur caramel que le moule à manqué.",
            favorite: true, timesCooked: 3, source: .edited,
            imageURL: "https://upload.wikimedia.org/wikipedia/commons/e/e5/Tarte_Tatin_a_la_Michalak.jpg",
            artist: "Shani Evenstein",
            articleURL: "https://fr.wikipedia.org/wiki/Tarte_Tatin",
            prompt: "une tarte tatin comme à la maison"
        ),
        RecipeSpec(
            title: "Blanquette de veau à l'ancienne",
            summary: "Un ragoût de veau en sauce blanche, avec ses carottes et ses champignons.",
            servings: 6, prep: 30, cook: 90,
            difficulty: .moyen, course: .plat, cuisine: "française",
            ingredients: [
                RecipeIngredient(quantity: 1.2, unit: .kilogram, name: "épaule de veau", note: "en cubes"),
                RecipeIngredient(quantity: 3, name: "carottes"),
                RecipeIngredient(quantity: 1, name: "oignon", note: "piqué de 2 clous de girofle"),
                RecipeIngredient(quantity: 250, unit: .gram, name: "champignons de Paris"),
                RecipeIngredient(quantity: 50, unit: .gram, name: "beurre"),
                RecipeIngredient(quantity: 50, unit: .gram, name: "farine"),
                RecipeIngredient(quantity: 20, unit: .centiliter, name: "crème fraîche épaisse"),
                RecipeIngredient(quantity: 1, name: "jaune d'œuf"),
                RecipeIngredient(name: "Sel", note: "au goût"),
            ],
            steps: [
                RecipeStep(text: "Mettre le veau dans une cocotte, couvrir d'eau froide et porter à frémissement."),
                RecipeStep(text: "Écumer soigneusement, puis ajouter les carottes et l'oignon clouté."),
                RecipeStep(text: "Laisser mijoter à couvert, à tout petits bouillons.", minutes: 75),
                RecipeStep(text: "Faire un roux blanc avec le beurre et la farine, sans le colorer."),
                RecipeStep(text: "Détendre le roux avec le bouillon de cuisson filtré, jusqu'à une sauce nappante."),
                RecipeStep(text: "Ajouter les champignons et laisser cuire.", minutes: 10),
                RecipeStep(text: "Hors du feu, lier avec la crème mélangée au jaune d'œuf. Ne plus faire bouillir."),
            ],
            tip: "La liaison crème et jaune d'œuf se fait hors du feu : si la sauce rebout ensuite, le jaune coagule et la sauce tranche.",
            allergens: ["lait", "gluten", "œuf"],
            tags: ["plat mijoté", "dimanche"],
            notes: nil,
            favorite: false, timesCooked: 1, source: .gemini,
            imageURL: "https://upload.wikimedia.org/wikipedia/commons/c/c3/Blanquette_de_veau_%C3%A0_l%27ancienne_04.jpg",
            artist: "Wikimedia Commons",
            articleURL: "https://fr.wikipedia.org/wiki/Blanquette_de_veau",
            prompt: "une blanquette de veau traditionnelle"
        ),
        RecipeSpec(
            title: "Risotto aux champignons",
            summary: "Un risotto crémeux, monté au beurre et au parmesan.",
            servings: 4, prep: 15, cook: 25,
            difficulty: .facile, course: .plat, cuisine: "italienne",
            ingredients: [
                RecipeIngredient(quantity: 320, unit: .gram, name: "riz arborio"),
                RecipeIngredient(quantity: 1, unit: .liter, name: "bouillon de volaille", note: "maintenu chaud"),
                RecipeIngredient(quantity: 300, unit: .gram, name: "champignons de saison"),
                RecipeIngredient(quantity: 2, name: "échalotes"),
                RecipeIngredient(quantity: 10, unit: .centiliter, name: "vin blanc sec"),
                RecipeIngredient(quantity: 60, unit: .gram, name: "parmesan", note: "râpé"),
                RecipeIngredient(quantity: 40, unit: .gram, name: "beurre", note: "très froid"),
            ],
            steps: [
                RecipeStep(text: "Faire suer les échalotes ciselées dans un peu de beurre, sans coloration."),
                RecipeStep(text: "Ajouter le riz et le nacrer jusqu'à ce que les grains deviennent translucides.", minutes: 2),
                RecipeStep(text: "Déglacer au vin blanc et laisser évaporer complètement."),
                RecipeStep(text: "Verser le bouillon chaud louche par louche, en remuant, en attendant l'absorption à chaque fois.", minutes: 18),
                RecipeStep(text: "Faire sauter les champignons à part, à feu vif, puis les incorporer."),
                RecipeStep(text: "Hors du feu, monter avec le beurre froid et le parmesan. Couvrir et laisser reposer.", minutes: 2),
            ],
            tip: "Le bouillon doit rester chaud : versé froid, il stoppe la cuisson à chaque louche et le riz cuit de façon inégale.",
            allergens: ["lait", "sulfites"],
            tags: ["végétarien", "rapide"],
            notes: nil,
            favorite: false, timesCooked: 0, source: .gemini,
            imageURL: "https://upload.wikimedia.org/wikipedia/commons/c/cc/Flickr_-_cyclonebill_-_Risotto_med_citron_og_gr%C3%B8nne_b%C3%B8nner.jpg",
            artist: "cyclonebill",
            articleURL: "https://fr.wikipedia.org/wiki/Risotto",
            prompt: "un risotto aux champignons crémeux"
        ),
    ]

    // MARK: - Content

    private struct Place { let lat: Double; let lon: Double; let country: String }

    private struct Spec {
        let gbifKey: Int
        let scientificName: String
        let frenchName: String
        let englishName: String
        let family: String
        let realm: Realm
        let animalGroup: AnimalGroup?
        let range: [String]
        let conservation: String?
        let imageURL: String
        let wikipediaURL: String
        let specificite: String
        let funFact: String
        let months: [Int]
        let toxicity: String?
        let places: [Place]
    }

    private static let specs: [Spec] = [
        Spec(
            gbifKey: 3033157,
            scientificName: "Hepatica nobilis",
            frenchName: "Hépatique à trois lobes",
            englishName: "Liverleaf",
            family: "Ranunculaceae",
            realm: .plant, animalGroup: nil,
            range: ["FR", "IT", "DE", "AT", "CH", "SE", "NO", "FI", "PL", "ES"],
            conservation: "LC",
            imageURL: "https://upload.wikimedia.org/wikipedia/commons/thumb/9/9b/Hepatica_nobilis_plant.JPG/500px-Hepatica_nobilis_plant.JPG",
            wikipediaURL: "https://fr.wikipedia.org/wiki/Hepatica_nobilis",
            specificite: "C'est l'une des toutes premières fleurs à percer le tapis de feuilles mortes des sous-bois à la sortie de l'hiver. Ses fleurs d'un bleu-violet très vif contrastent fortement avec les couleurs ternes de la fin d'hiver. Ses feuilles épaisses, d'un vert sombre, sont découpées en trois lobes caractéristiques.",
            funFact: "Son nom vient d'une ancienne croyance médicale, la « théorie des signatures » : on pensait au Moyen Âge que Dieu avait donné aux plantes la forme des organes qu'elles devaient soigner. Sa feuille à trois lobes, parfois violacée en dessous, ressemblant à un foie humain, on l'utilisait — à tort — contre les maladies hépatiques.",
            months: [2, 3, 4],
            toxicity: "Légèrement toxique à l'état frais comme la plupart des renoncules.",
            places: [Place(lat: 45.9237, lon: 6.8694, country: "FR"),
                     Place(lat: 46.4983, lon: 11.3548, country: "IT")]
        ),
        Spec(
            gbifKey: 3120060,
            scientificName: "Petasites albus",
            frenchName: "Pétasite blanc",
            englishName: "White Butterbur",
            family: "Asteraceae",
            realm: .plant, animalGroup: nil,
            range: ["FR", "DE", "AT", "CH", "IT", "PL", "CZ", "SK", "SI"],
            conservation: "LC",
            imageURL: "https://upload.wikimedia.org/wikipedia/commons/thumb/2/22/Petasites_albus_a1.jpg/500px-Petasites_albus_a1.jpg",
            wikipediaURL: "https://fr.wikipedia.org/wiki/P%C3%A9tasite_blanc",
            specificite: "Cette plante affectionne les milieux humides, les bords de ruisseaux et les ravins montagneux. Sa grande particularité est de fleurir très tôt au printemps, avant même que ses feuilles ne poussent : on ne voit d'abord que des tiges florales dressées portant des capitules blanchâtres.",
            funFact: "Le nom Petasites vient du grec petasos, un chapeau à larges bords porté par les bergers de l'Antiquité — car plus tard dans la saison, les feuilles deviennent si gigantesques qu'elles pourraient servir de parapluie. On s'en servait autrefois pour envelopper les mottes de beurre et les garder au frais.",
            months: [3, 4, 5],
            toxicity: nil,
            places: [Place(lat: 45.8992, lon: 6.6889, country: "FR")]
        ),
        Spec(
            gbifKey: 1898286,
            scientificName: "Vanessa atalanta",
            frenchName: "Vulcain",
            englishName: "Red Admiral",
            family: "Nymphalidae",
            realm: .animal, animalGroup: .insect,
            range: ["FR", "ES", "IT", "DE", "GB", "BE", "NL", "CH", "AT", "PT", "SE"],
            conservation: "LC",
            imageURL: "https://upload.wikimedia.org/wikipedia/commons/thumb/2/24/VanessaAtalanta_Closeup.jpg/500px-VanessaAtalanta_Closeup.jpg",
            wikipediaURL: "https://fr.wikipedia.org/wiki/Vulcain_(papillon)",
            specificite: "Reconnaissable entre tous à ses ailes noir velouté barrées d'une bande orange vif et ponctuées de blanc à l'apex. On le rencontre dans les jardins, les lisières et les vergers, souvent posé sur les fruits tombés dont il aspire le jus fermenté à l'automne.",
            funFact: "C'est un grand migrateur : chaque printemps, des vagues de vulcains remontent d'Afrique du Nord et du bassin méditerranéen jusqu'en Scandinavie. Un papillon de deux grammes peut ainsi parcourir plusieurs milliers de kilomètres au cours de sa vie.",
            months: [4, 5, 6, 7, 8, 9, 10],
            toxicity: nil,
            places: [Place(lat: 48.8566, lon: 2.3522, country: "FR"),
                     Place(lat: 50.8503, lon: 4.3517, country: "BE")]
        ),
        Spec(
            gbifKey: 5219243,
            scientificName: "Vulpes vulpes",
            frenchName: "Renard roux",
            englishName: "Red Fox",
            family: "Canidae",
            realm: .animal, animalGroup: .mammal,
            range: ["FR", "ES", "IT", "DE", "GB", "IE", "SE", "NO", "FI", "PL", "AT", "CH", "PT", "GR"],
            conservation: "LC",
            imageURL: "https://upload.wikimedia.org/wikipedia/commons/thumb/d/d2/Portrait_of_a_red_fox_in_Rautas_fj%C3%A4llurskog_%28cropped%29.jpg/500px-Portrait_of_a_red_fox_in_Rautas_fj%C3%A4llurskog_%28cropped%29.jpg",
            wikipediaURL: "https://fr.wikipedia.org/wiki/Renard_roux",
            specificite: "Le plus répandu des carnivores sauvages d'Europe, aussi à l'aise en forêt qu'en pleine ville. Son pelage roux, son ventre clair et sa longue queue touffue à bout blanc le rendent inconfondable. Surtout actif au crépuscule et la nuit.",
            funFact: "Le renard chasse à l'oreille : il détecte un campagnol sous trente centimètres de neige, puis bondit à la verticale pour retomber dessus. Des études suggèrent qu'il oriente ses sauts selon le champ magnétique terrestre, comme une boussole vivante.",
            months: [1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12],
            toxicity: "Ne jamais approcher ni nourrir un animal sauvage.",
            places: [Place(lat: 45.7640, lon: 4.8357, country: "FR")]
        ),
        // Three plants at home, for Flore's "Chez moi".
        Spec(
            gbifKey: 2868241,
            scientificName: "Monstera deliciosa",
            frenchName: "Faux philodendron",
            englishName: "Swiss cheese plant",
            family: "Araceae",
            realm: .plant, animalGroup: nil,
            range: [],
            conservation: nil,
            imageURL: "https://upload.wikimedia.org/wikipedia/commons/thumb/2/2e/Monstera_deliciosa2.jpg/500px-Monstera_deliciosa2.jpg",
            wikipediaURL: "https://fr.wikipedia.org/wiki/Faux_philodendron",
            specificite: "Une liane des forêts tropicales du Mexique et d'Amérique centrale, devenue l'une des plantes d'intérieur les plus répandues. Ses grandes feuilles vernissées se découpent et se percent en grandissant ; ses racines aériennes l'aident à grimper.",
            funFact: "Dans son pays d'origine, son fruit mûr se mange, d'où son nom d'espèce, deliciosa. Encore vert, il irrite fortement la bouche.",
            months: [],
            toxicity: "Feuilles et tiges irritantes si on les mâchonne : à tenir loin des chats, des chiens et des jeunes enfants.",
            places: [Place(lat: 48.8606, lon: 2.3376, country: "FR")]
        ),
        Spec(
            gbifKey: 2868323,
            scientificName: "Epipremnum aureum",
            frenchName: "Pothos",
            englishName: "Golden pothos",
            family: "Araceae",
            realm: .plant, animalGroup: nil,
            range: [],
            conservation: nil,
            imageURL: "https://upload.wikimedia.org/wikipedia/commons/thumb/6/62/Money_Plant_%28Epipremnum_aureum%29_4.jpg/500px-Money_Plant_%28Epipremnum_aureum%29_4.jpg",
            wikipediaURL: "https://fr.wikipedia.org/wiki/Epipremnum_aureum",
            specificite: "Une liane de Polynésie française aux feuilles en cœur panachées de jaune. Très tolérante, elle retombe d'une étagère ou grimpe sur un tuteur, et se bouture dans un simple verre d'eau.",
            funFact: "Elle ne fleurit presque jamais, en culture comme dans la nature : c'est pourquoi les botanistes ont longtemps hésité sur le genre auquel la rattacher.",
            months: [],
            toxicity: "Toxique pour les chats et les chiens s'ils la mâchonnent.",
            places: [Place(lat: 48.8606, lon: 2.3376, country: "FR")]
        ),
        Spec(
            gbifKey: 11041822,
            scientificName: "Dracaena trifasciata",
            frenchName: "Langue de belle-mère",
            englishName: "Snake plant",
            family: "Asparagaceae",
            realm: .plant, animalGroup: nil,
            range: [],
            conservation: nil,
            imageURL: "https://upload.wikimedia.org/wikipedia/commons/thumb/f/fb/Snake_Plant_%28Sansevieria_trifasciata_%27Laurentii%27%29.jpg/500px-Snake_Plant_%28Sansevieria_trifasciata_%27Laurentii%27%29.jpg",
            wikipediaURL: "https://fr.wikipedia.org/wiki/Sansevieria_trifasciata",
            specificite: "Une plante succulente d'Afrique de l'Ouest tropicale, aux feuilles dressées et rigides, rayées de vert sombre. Elle garde l'eau dans ses feuilles et supporte l'oubli bien mieux que l'excès d'eau.",
            funFact: "Longtemps rangée parmi les sansevières, elle a rejoint les dracénas quand l'analyse de leur ADN a montré qu'elle en faisait partie.",
            months: [],
            toxicity: "Toxique pour les chats et les chiens s'ils la mâchonnent.",
            places: [Place(lat: 48.8606, lon: 2.3376, country: "FR")]
        ),
    ]

    // MARK: - Plants at home

    /// The three plants at home, with their care cards written out, and a
    /// question about a yellow leaf sent with a photo.
    static func seedHousePlants(into context: ModelContext) {
        let existing = (try? context.fetch(FetchDescriptor<HousePlant>())) ?? []
        guard existing.isEmpty else { return }
        let species = (try? context.fetch(FetchDescriptor<Species>())) ?? []

        for (index, sample) in housePlants.enumerated() {
            guard let match = species.first(where: { $0.gbifKey == sample.gbifKey }) else { continue }
            let plant = HousePlant(sightingID: nil, photoRelativePath: "")
            plant.nickname = sample.nickname
            plant.speciesKey = match.gbifKey
            plant.scientificName = match.scientificName
            plant.frenchName = match.frenchName
            plant.care = sample.care
            plant.createdAt = Date().addingTimeInterval(-Double(3 - index) * 86_400)
            if index == 0 {
                let question = ChatTurn(role: .user, text: "Une feuille du bas jaunit, c'est grave ?")
                plant.chat = [
                    question,
                    ChatTurn(role: .model, text: "Une seule feuille du bas qui jaunit, c'est le plus souvent une vieille feuille que la plante abandonne : rien de grave si les nouvelles sont belles.\n\nSi plusieurs jaunissent en même temps et que la terre reste humide plusieurs jours, c'est un excès d'eau. Enfoncez un doigt dans la terre : arrosez seulement quand les trois premiers centimètres sont secs, et videz la soucoupe."),
                ]
                if let photo = yellowLeafPhoto(), let name = try? PhotoStore(folder: "Plants").save(photo, id: UUID()) {
                    plant.chatPhotos = [ChatPhoto(messageID: question.id, name: name)]
                }
            }
            context.insert(plant)
        }
    }

    /// A drawn yellow leaf, standing in for the photo of one.
    private static func yellowLeafPhoto() -> Data? {
        let size = CGSize(width: 600, height: 600)
        let image = UIGraphicsImageRenderer(size: size).image { context in
            UIColor(red: 0.86, green: 0.89, blue: 0.80, alpha: 1).setFill()
            context.fill(CGRect(origin: .zero, size: size))
            let configuration = UIImage.SymbolConfiguration(pointSize: 360, weight: .regular)
            let leaf = UIImage(systemName: "leaf.fill", withConfiguration: configuration)?
                .withTintColor(UIColor(red: 0.85, green: 0.70, blue: 0.20, alpha: 1), renderingMode: .alwaysOriginal)
            leaf?.draw(in: CGRect(x: 110, y: 110, width: 380, height: 380))
        }
        return image.jpegData(compressionQuality: 0.85)
    }

    private struct HousePlantSample {
        let gbifKey: Int
        let nickname: String?
        let care: PlantCare
    }

    private static let housePlants: [HousePlantSample] = [
        HousePlantSample(
            gbifKey: 2868241,
            nickname: "Le monstera du salon",
            care: PlantCare(
                waterPerMonthGrowing: 4, waterPerMonthResting: 2,
                whenToWater: "Quand les 3 premiers centimètres de terre sont secs : arrosez jusqu'à ce que l'eau coule dessous, puis videz la soucoupe.",
                tooMuchWater: ["Feuilles du bas qui jaunissent", "Taches brunes cernées de jaune", "Terre humide qui sent le moisi"],
                tooLittleWater: ["Feuilles qui retombent et s'enroulent", "Bords bruns et secs"],
                light: .bright,
                placement: "À un ou deux mètres d'une fenêtre est ou ouest, à l'abri du soleil de midi.",
                tooMuchLight: ["Taches brûlées, décolorées", "Feuilles ternes et jaunâtres"],
                tooLittleLight: ["Nouvelles feuilles sans découpes", "Tiges qui s'allongent vers la fenêtre"],
                watch: [
                    PlantWatch(kind: .toxicity, text: "Toxique pour les chats, les chiens et les enfants s'il est mâchonné."),
                    PlantWatch(kind: .temperature, text: "Jamais sous 12 °C ; loin des radiateurs et des courants d'air."),
                    PlantWatch(kind: .other, text: "Dépoussiérez les feuilles avec un chiffon humide."),
                ]
            )
        ),
        HousePlantSample(
            gbifKey: 2868323,
            nickname: nil,
            care: PlantCare(
                waterPerMonthGrowing: 4, waterPerMonthResting: 2,
                whenToWater: "Quand la moitié de la terre est sèche ; des feuilles un peu molles sont le signal.",
                tooMuchWater: ["Feuilles jaunes, d'abord en bas", "Taches noires sur les tiges"],
                tooLittleWater: ["Feuilles molles et pendantes", "Bords qui brunissent"],
                light: .medium,
                placement: "Dans une pièce claire, loin du soleil direct ; elle supporte un coin moins lumineux.",
                tooMuchLight: ["Feuilles pâles, délavées", "Taches brûlées"],
                tooLittleLight: ["Panachure jaune qui disparaît", "Feuilles petites et espacées"],
                watch: [
                    PlantWatch(kind: .toxicity, text: "Toxique pour les chats et les chiens."),
                    PlantWatch(kind: .temperature, text: "Au-dessus de 15 °C."),
                ]
            )
        ),
        HousePlantSample(
            gbifKey: 11041822,
            nickname: nil,
            care: PlantCare(
                waterPerMonthGrowing: 2, waterPerMonthResting: 1,
                whenToWater: "Seulement quand la terre est sèche sur toute sa hauteur, sans jamais verser d'eau au cœur des feuilles.",
                tooMuchWater: ["Base des feuilles molle et brune", "Feuilles qui se couchent"],
                tooLittleWater: ["Feuilles ridées, plissées", "Pointes qui sèchent"],
                light: .bright,
                placement: "Près d'une fenêtre ; un peu de soleil direct ne la gêne pas.",
                tooMuchLight: ["Feuilles jaunies, décolorées"],
                tooLittleLight: ["Feuilles molles qui penchent", "Rayures qui pâlissent"],
                watch: [
                    PlantWatch(kind: .toxicity, text: "Toxique pour les chats et les chiens."),
                    PlantWatch(kind: .repotting, text: "Rempotez seulement quand les racines déforment le pot."),
                ]
            )
        ),
    ]
}
#endif
