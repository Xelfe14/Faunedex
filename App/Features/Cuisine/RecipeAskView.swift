import SwiftUI
import FlaunedexCore

/// Ask for a recipe. A precise dish comes back as its recipe; a general
/// request ("6 sandwichs végétariens") as dishes to choose from.
///
/// The number of eaters and the constraints are separate fields rather than
/// left to the sentence, because they are the two things that must reach the
/// model exactly: quantities are computed for that count, and a dietary
/// constraint buried in prose is a constraint that gets forgotten.
struct RecipeAskView: View {
    @Environment(RecipeStore.self) private var store
    @Environment(APIKeys.self) private var keys

    @State private var query: String
    @State private var servings = 4
    /// Remembered across launches: cooking with the season is the default,
    /// and a cook who turns it off for a while shouldn't have to keep doing so.
    @AppStorage("cookSeasonal") private var cookSeasonal = true
    @State private var constraints = ""
    @State private var maxMinutes: Int?
    @State private var created: Recipe?
    @State private var proposals: [RecipeProposal]
    /// The request the proposals answer, so a picked dish keeps its servings
    /// and constraints.
    @State private var proposalRequest: RecipeRequest?
    @State private var picking: RecipeProposal?
    @State private var errorMessage: String?

    @FocusState private var queryFocused: Bool

    /// Starting points, so the screen is never a blank box.
    private let ideas: [(String, String)] = [
        ("6 sandwichs végétariens", "square.grid.2x2"),
        ("une tarte aux poireaux", "fork.knife"),
        ("un curry thaï vert au poulet", "flame"),
        ("une soupe d'automne", "leaf"),
        ("un gâteau au chocolat sans gluten", "birthday.cake"),
        ("avec ce qui traîne au frigo", "refrigerator"),
    ]

    /// `initialQuery` pre-fills the request, as when the seasonal calendar
    /// asks for "une recette avec poireau".
    init(initialQuery: String = "", proposals: [RecipeProposal] = []) {
        _query = State(initialValue: initialQuery)
        _proposals = State(initialValue: proposals)
    }

    private var canAsk: Bool {
        keys.hasGeminiKey && !query.trimmingCharacters(in: .whitespaces).isEmpty && !store.isWorking
    }

    var body: some View {
        Form {
            if !keys.hasGeminiKey {
                Section {
                    Label("Clé Gemini : Réglages", systemImage: "key.fill")
                        .font(.subheadline)
                        .foregroundStyle(.orange)
                }
            }

            Section {
                TextField("Une envie, un plat, des ingrédients…", text: $query, axis: .vertical)
                    .lineLimit(2...5)
                    .focused($queryFocused)
                if query.isEmpty {
                    FlowRow(spacing: 8) {
                        ForEach(ideas, id: \.0) { idea in
                            Button {
                                query = idea.0
                                queryFocused = true
                            } label: {
                                Label(idea.0, systemImage: idea.1)
                                    .font(.footnote.weight(.medium))
                                    .padding(.horizontal, 10).padding(.vertical, 7)
                                    .background(Theme.cuisine.opacity(0.12), in: Capsule())
                            }
                            .buttonStyle(.plain)
                            .foregroundStyle(Theme.cuisine)
                        }
                    }
                    .padding(.vertical, 4)
                }
            }

            Section {
                Stepper {
                    Label("\(servings)", systemImage: "person.2.fill")
                        .accessibilityLabel("\(servings) personne\(servings > 1 ? "s" : "")")
                } onIncrement: {
                    servings = min(24, servings + 1)
                } onDecrement: {
                    servings = max(1, servings - 1)
                }
                Toggle(isOn: $cookSeasonal) {
                    Label(SeasonCalendar.monthName(SeasonCalendar.currentMonth()).capitalized, systemImage: "leaf.fill")
                        .accessibilityLabel("Cuisiner de saison")
                }
                Picker(selection: $maxMinutes) {
                    Text("∞").tag(Int?.none)
                    ForEach([15, 30, 45, 60, 90], id: \.self) { minutes in
                        Text(Formatting.duration(minutes: minutes)).tag(Int?.some(minutes))
                    }
                } label: {
                    Label("Temps", systemImage: "timer")
                }
                Label {
                    TextField("Végétarien, sans lactose…", text: $constraints, axis: .vertical)
                        .lineLimit(1...3)
                } icon: {
                    Image(systemName: "slider.horizontal.3")
                }
            }

            Section {
                Button(action: ask) {
                    HStack {
                        if store.isWorking && picking == nil {
                            ProgressView().tint(Theme.cuisine)
                        } else {
                            Image(systemName: "sparkles")
                        }
                        Text("Demander")
                        Spacer()
                    }
                    .font(.headline)
                }
                .disabled(!canAsk)
            }

            if let errorMessage {
                Section {
                    Label(errorMessage, systemImage: "exclamationmark.triangle")
                        .font(.subheadline)
                        .foregroundStyle(.orange)
                }
            }

            if !proposals.isEmpty {
                Section {
                    ForEach(proposals) { proposal in
                        Button {
                            pick(proposal)
                        } label: {
                            ProposalRow(proposal: proposal, isWriting: picking == proposal)
                        }
                        .buttonStyle(.plain)
                        .disabled(store.isWorking)
                    }
                } header: {
                    Label("\(proposals.count)", systemImage: "square.grid.2x2")
                }
            }

            Section {
                NavigationLink {
                    RecipeDictationView()
                } label: {
                    Label("Dicter une recette", systemImage: "mic.fill")
                }
                Button {
                    created = store.createBlank()
                } label: {
                    Label("Écrire une recette", systemImage: "square.and.pencil")
                }
            }
        }
        .navigationTitle("Nouvelle recette")
        .navigationBarTitleDisplayMode(.inline)
        .tint(Theme.cuisine)
        .animation(.default, value: proposals)
        .navigationDestination(item: $created) { recipe in
            RecipeDetailView(recipe: recipe)
        }
    }

    private var request: RecipeRequest {
        RecipeRequest(
            query: query.trimmingCharacters(in: .whitespacesAndNewlines),
            servings: servings,
            constraints: constraints.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                ? nil : constraints,
            maxMinutes: maxMinutes,
            seasonalMonth: cookSeasonal ? SeasonCalendar.currentMonth() : nil
        )
    }

    private func ask() {
        errorMessage = nil
        let request = self.request
        Task {
            do {
                switch try await store.ask(request: request) {
                case .recipe(let recipe):
                    proposals = []
                    created = recipe
                case .proposals(let found):
                    proposalRequest = request
                    proposals = found
                    queryFocused = false
                }
            } catch {
                errorMessage = (error as? LocalizedError)?.errorDescription
                    ?? RecipeStore.frenchMessage(for: error)
            }
        }
    }

    /// Write the recipe of the dish picked, for the same eaters and constraints.
    private func pick(_ proposal: RecipeProposal) {
        errorMessage = nil
        picking = proposal
        var request = proposalRequest ?? self.request
        request.query = proposal.pitch.isEmpty ? proposal.title : "\(proposal.title) : \(proposal.pitch)"
        Task {
            defer { picking = nil }
            do {
                created = try await store.generate(request: request)
            } catch {
                errorMessage = (error as? LocalizedError)?.errorDescription
                    ?? RecipeStore.frenchMessage(for: error)
            }
        }
    }
}

/// One dish offered for a general request.
private struct ProposalRow: View {
    let proposal: RecipeProposal
    let isWriting: Bool

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            ZStack {
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(Theme.cuisine.opacity(0.12))
                    .frame(width: 44, height: 44)
                if isWriting {
                    ProgressView().tint(Theme.cuisine)
                } else {
                    Image(systemName: "fork.knife")
                        .foregroundStyle(Theme.cuisine)
                }
            }
            VStack(alignment: .leading, spacing: 3) {
                Text(proposal.title)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.primary)
                if !proposal.pitch.isEmpty {
                    Text(proposal.pitch)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                if let minutes = proposal.minutes {
                    Label(Formatting.duration(minutes: minutes), systemImage: "timer")
                        .font(.caption2.weight(.medium))
                        .foregroundStyle(Theme.cuisine)
                }
            }
            Spacer(minLength: 0)
            Image(systemName: "chevron.right")
                .font(.footnote.weight(.semibold))
                .foregroundStyle(.tertiary)
        }
        .contentShape(Rectangle())
        .padding(.vertical, 2)
    }
}
