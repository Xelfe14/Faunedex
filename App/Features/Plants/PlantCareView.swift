import SwiftUI
import SwiftData
import FlaunedexCore

/// A plant's care card: water, light, what to watch, read at a glance; and
/// the conversation about it, one tap away.
struct PlantCareView: View {
    let plant: HousePlant

    @Environment(HousePlantStore.self) private var store
    @Environment(\.dismiss) private var dismiss

    @State private var renaming = false
    @State private var newName = ""
    @State private var confirmingDelete = false
    @State private var checking: Sighting?

    private var sighting: Sighting? { store.sighting(of: plant) }
    private var stage: HousePlantStore.Stage { store.stage(of: plant) }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                hero
                switch stage {
                case .ready:
                    if let care = plant.care {
                        WaterCard(care: care)
                        LightCard(care: care)
                        if !care.watch.isEmpty { WatchCard(watch: care.watch) }
                    }
                case .identifying:
                    status("sparkle.magnifyingglass", "Identification…", pulsing: true)
                case .writing:
                    status("wand.and.stars", "Fiche en cours…", pulsing: true)
                case .careFailed(let message):
                    VStack(alignment: .leading, spacing: 10) {
                        Label(message, systemImage: "exclamationmark.triangle.fill")
                            .font(.subheadline)
                            .foregroundStyle(.orange)
                        Button {
                            Task { await store.writeCare(for: plant) }
                        } label: {
                            Label("Réessayer", systemImage: "arrow.clockwise")
                                .font(.subheadline.weight(.semibold))
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(16)
                    .cardSurface()
                case .toCheck:
                    toCheck
                case .notAPlant:
                    VStack(spacing: 12) {
                        status("leaf.arrow.triangle.circlepath", "Pas une plante", pulsing: false)
                        Button(role: .destructive) {
                            confirmingDelete = true
                        } label: {
                            Label("Retirer", systemImage: "trash")
                        }
                    }
                }
            }
            .padding()
        }
        .canvasBackground()
        .safeAreaInset(edge: .bottom) { chatButton }
        .navigationTitle(plant.displayName)
        .navigationBarTitleDisplayMode(.inline)
        .tint(Theme.flora)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    Button {
                        newName = plant.nickname ?? ""
                        renaming = true
                    } label: {
                        Label("Renommer", systemImage: "pencil")
                    }
                    if plant.scientificName != nil {
                        Button {
                            Task { await store.writeCare(for: plant) }
                        } label: {
                            Label("Réécrire la fiche", systemImage: "wand.and.stars")
                        }
                        .disabled(store.writing.contains(plant.id))
                    }
                    Button(role: .destructive) {
                        confirmingDelete = true
                    } label: {
                        Label("Retirer de chez moi", systemImage: "trash")
                    }
                } label: {
                    Image(systemName: "ellipsis.circle")
                }
            }
        }
        .alert("Nom", isPresented: $renaming) {
            TextField(plant.frenchName ?? "Nom", text: $newName)
            Button("OK") { store.rename(plant, to: newName) }
            Button("Annuler", role: .cancel) {}
        }
        .confirmationDialog("Retirer \(plant.displayName) ?", isPresented: $confirmingDelete, titleVisibility: .visible) {
            Button("Retirer", role: .destructive) { remove() }
            Button("Annuler", role: .cancel) {}
        }
        .sheet(item: $checking) { sighting in
            AnalysisView(sighting: sighting)
        }
        .task(id: sighting?.statusRaw) { await store.refresh(plant) }
    }

    // MARK: Parts

    private var hero: some View {
        Color.clear
            .frame(height: 240)
            .frame(maxWidth: .infinity)
            .overlay { PlantPhoto(plant: plant) }
            .overlay {
                LinearGradient(colors: [.clear, .black.opacity(0.45)], startPoint: .center, endPoint: .bottom)
                    .allowsHitTesting(false)
            }
            .clipShape(RoundedRectangle(cornerRadius: Theme.cardRadius, style: .continuous))
            .overlay(alignment: .bottomLeading) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(plant.displayName)
                        .font(Theme.display(24))
                    if let name = plant.scientificName {
                        Text(name).font(.subheadline).italic().opacity(0.85)
                    }
                }
                .foregroundStyle(.white)
                .shadow(color: .black.opacity(0.45), radius: 6)
                .padding(16)
            }
            .overlay(alignment: .topTrailing) {
                if let species = store.species(of: plant) {
                    NavigationLink {
                        SpeciesDetailView(species: species)
                    } label: {
                        DexNumber(number: species.dexNumber, tint: Theme.flora, onPhoto: true)
                    }
                    .padding(10)
                    .accessibilityLabel("Fiche de l'espèce")
                }
            }
    }

    private func status(_ symbol: String, _ text: String, pulsing: Bool) -> some View {
        HStack(spacing: 12) {
            Image(systemName: symbol)
                .font(.title2)
                .foregroundStyle(Theme.flora)
                .symbolEffect(.pulse, options: .repeating, isActive: pulsing)
            Text(text).font(.headline)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .cardSurface()
    }

    @ViewBuilder private var toCheck: some View {
        if let sighting {
            Button {
                checking = sighting
            } label: {
                HStack(spacing: 12) {
                    Image(systemName: "questionmark.circle.fill")
                        .font(.title2)
                        .foregroundStyle(.orange)
                    Text("À vérifier").font(.headline).foregroundStyle(.primary)
                    Spacer()
                    Image(systemName: "chevron.right").foregroundStyle(.tertiary)
                }
                .padding(16)
                .cardSurface()
            }
            .buttonStyle(.plain)
        } else {
            status("questionmark.circle.fill", "Plante inconnue", pulsing: false)
        }
    }

    @ViewBuilder private var chatButton: some View {
        if plant.scientificName != nil {
            NavigationLink {
                PlantChatView(plant: plant)
            } label: {
                HStack(spacing: 10) {
                    Image(systemName: "bubble.left.and.text.bubble.right.fill")
                    Text("Discuter")
                    if !plant.chat.isEmpty {
                        Text("\(plant.chat.count / 2)")
                            .font(.caption.weight(.bold).monospacedDigit())
                            .padding(.horizontal, 7).padding(.vertical, 2)
                            .background(.white.opacity(0.25), in: Capsule())
                    }
                    Spacer()
                    Image(systemName: "camera.fill").opacity(0.8)
                }
                .font(.headline)
                .foregroundStyle(.white)
                .padding(.horizontal, 18).padding(.vertical, 14)
                .background(Theme.flora, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            }
            .padding(.horizontal)
            .padding(.vertical, 8)
            .background(.bar)
        }
    }

    /// Leave the card before the plant goes, so nothing reads it afterwards.
    private func remove() {
        let plant = plant
        let store = store
        dismiss()
        Task {
            try? await Task.sleep(for: .milliseconds(450))
            store.delete(plant)
        }
    }
}

// MARK: - The card's sections

/// A section's title: an icon in its colour and one word.
private struct CardTitle: View {
    let text: String
    let symbol: String
    let tint: Color

    var body: some View {
        Label(text, systemImage: symbol)
            .font(Theme.display(17))
            .foregroundStyle(tint)
    }
}

/// An icon, then a sentence.
private struct IconLine: View {
    let symbol: String
    let text: String
    var tint: Color = .secondary

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Image(systemName: symbol)
                .foregroundStyle(tint)
                .frame(width: 22)
            Text(text)
                .font(.subheadline)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

/// Too much on one side, not enough on the other: the signs to look for.
private struct SignsColumns: View {
    let tooMuchTitle: String
    let tooMuch: [String]
    let tooLittleTitle: String
    let tooLittle: [String]

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            column(tooMuchTitle, symbol: "plus.circle.fill", tint: .orange, signs: tooMuch)
            column(tooLittleTitle, symbol: "minus.circle.fill", tint: .blue, signs: tooLittle)
        }
    }

    private func column(_ title: String, symbol: String, tint: Color, signs: [String]) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Label(title, systemImage: symbol)
                .font(.caption.weight(.bold))
                .foregroundStyle(tint)
            ForEach(signs, id: \.self) { sign in
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Circle().fill(tint.opacity(0.6)).frame(width: 5, height: 5)
                    Text(sign)
                        .font(.footnote)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .padding(10)
        .background(tint.opacity(0.08), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }
}

private struct WaterCard: View {
    let care: PlantCare

    private var growingNow: Bool {
        (4...9).contains(Calendar.current.component(.month, from: .now))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            CardTitle(text: "Arrosage", symbol: "drop.fill", tint: .blue)
            HStack(spacing: 10) {
                season(symbol: "sun.max.fill", months: "avr. – sept.", count: care.waterPerMonthGrowing,
                       current: growingNow)
                season(symbol: "snowflake", months: "oct. – mars", count: care.waterPerMonthResting,
                       current: !growingNow)
            }
            if !care.whenToWater.isEmpty {
                IconLine(symbol: "hand.point.down.fill", text: care.whenToWater, tint: .blue)
            }
            SignsColumns(tooMuchTitle: "Trop d'eau", tooMuch: care.tooMuchWater,
                         tooLittleTitle: "Soif", tooLittle: care.tooLittleWater)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .cardSurface()
    }

    private func season(symbol: String, months: String, count: Int, current: Bool) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 5) {
                Image(systemName: symbol)
                Text(months)
            }
            .font(.caption.weight(.semibold))
            .foregroundStyle(current ? Color.blue : .secondary)
            WaterCount(count: count)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background(Color.blue.opacity(current ? 0.12 : 0.04), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(Color.blue.opacity(current ? 0.35 : 0), lineWidth: 1.5)
        )
        .accessibilityElement(children: .combine)
    }
}

private struct LightCard: View {
    let care: PlantCare

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            CardTitle(text: "Lumière", symbol: "sun.max.fill", tint: Theme.treasure)
            HStack(spacing: 10) {
                LightGauge(light: care.light, size: 20)
                Text(care.light.frenchLabel)
                    .font(.subheadline.weight(.semibold))
            }
            if !care.placement.isEmpty {
                IconLine(symbol: "mappin.and.ellipse", text: care.placement, tint: Theme.treasure)
            }
            SignsColumns(tooMuchTitle: "Trop", tooMuch: care.tooMuchLight,
                         tooLittleTitle: "Pas assez", tooLittle: care.tooLittleLight)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .cardSurface()
    }
}

private struct WatchCard: View {
    let watch: [PlantWatch]

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            CardTitle(text: "À surveiller", symbol: "eye.fill", tint: Theme.flora)
            ForEach(watch, id: \.self) { item in
                IconLine(symbol: item.kind.symbolName, text: item.text, tint: item.kind.tint)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .cardSurface()
    }
}

extension PlantWatch.Kind {
    var symbolName: String {
        switch self {
        case .temperature: return "thermometer.medium"
        case .humidity: return "humidity.fill"
        case .pests: return "ladybug.fill"
        case .toxicity: return "exclamationmark.shield.fill"
        case .feeding: return "leaf.arrow.triangle.circlepath"
        case .repotting: return "arrow.up.square.fill"
        case .other: return "eye.fill"
        }
    }

    var tint: Color {
        switch self {
        case .toxicity: return .red
        case .pests: return .orange
        case .temperature: return Theme.cuisine
        case .humidity: return .blue
        default: return Theme.flora
        }
    }
}
