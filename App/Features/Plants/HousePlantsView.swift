import SwiftUI
import SwiftData
import UIKit
import FlaunedexCore

/// Flore's "Chez moi": every plant at home on one screen, each with what it
/// needs at a glance. The camera adds one; its card is written once it is
/// identified. Sits inside Flore's navigation stack.
struct HousePlantsView: View {
    @Environment(HousePlantStore.self) private var store
    @Query(sort: \HousePlant.createdAt) private var plants: [HousePlant]
    @Query private var sightings: [Sighting]

    @State private var capturing = false
    @State private var opened: HousePlant?

    private let columns = [GridItem(.adaptive(minimum: 158), spacing: 14)]

    /// Changes whenever one of the plants' identifications moves on, so the
    /// cards waiting for it are written then.
    private var progress: String {
        let ids = Set(plants.compactMap(\.sightingID))
        return sightings.filter { ids.contains($0.id) }.map { "\($0.id)\($0.statusRaw)" }.sorted().joined()
            + "\(plants.count)"
    }

    var body: some View {
        Group {
            if plants.isEmpty {
                empty
            } else {
                ScrollView {
                    LazyVGrid(columns: columns, spacing: 14) {
                        ForEach(plants) { plant in
                            NavigationLink { PlantCareView(plant: plant) } label: {
                                PlantTile(plant: plant)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding()
                }
            }
        }
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    capturing = true
                } label: {
                    Image(systemName: "camera.fill")
                }
                .accessibilityLabel("Ajouter une plante")
            }
        }
        .navigationDestination(item: $opened) { plant in
            PlantCareView(plant: plant)
        }
        .fullScreenCover(isPresented: $capturing) {
            PlantCaptureCover { sighting in
                let plant = store.add(from: sighting)
                capturing = false
                opened = plant
            }
        }
        .task(id: progress) { await store.refresh(plants) }
    }

    private var empty: some View {
        VStack(spacing: 22) {
            EmptyStateView(title: "Vos plantes", systemImage: "house.fill", tint: Theme.flora)
                .frame(height: 220)
            Button {
                capturing = true
            } label: {
                Label("Photographier une plante", systemImage: "camera.fill")
                    .font(.headline)
                    .padding(.horizontal, 22).padding(.vertical, 13)
                    .background(Theme.flora, in: Capsule())
                    .foregroundStyle(.white)
            }
            HStack(spacing: 18) {
                Image(systemName: "camera.viewfinder")
                Image(systemName: "arrow.right").font(.subheadline).foregroundStyle(.tertiary)
                Image(systemName: "drop.fill")
                Image(systemName: "sun.max.fill")
                Image(systemName: "bubble.left.and.text.bubble.right.fill")
            }
            .font(.title3)
            .foregroundStyle(Theme.flora.opacity(0.7))
            .accessibilityHidden(true)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(.bottom, 60)
    }
}

/// One plant on the grid: its photo, its name, how often it drinks this
/// season and how much light it wants, or where its card is at.
struct PlantTile: View {
    let plant: HousePlant

    @Environment(HousePlantStore.self) private var store

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            // The frame is set first and the photo laid over it: a wide photo
            // filling a fixed height would otherwise widen the tile.
            Color.clear
                .frame(height: 132)
                .frame(maxWidth: .infinity)
                .overlay { PlantPhoto(plant: plant) }
                .clipped()
                .overlay(alignment: .topTrailing) { stageBadge.padding(8) }

            VStack(alignment: .leading, spacing: 6) {
                Text(plant.displayName)
                    .font(Theme.display(15, weight: .semibold))
                    .lineLimit(1)
                if plant.care != nil {
                    HStack(spacing: 10) {
                        WaterCount(count: plant.waterPerMonth(), compact: true)
                        LightGauge(light: plant.light, size: 11)
                    }
                } else if let name = plant.scientificName {
                    Text(name).font(.caption2).italic().foregroundStyle(.secondary).lineLimit(1)
                } else {
                    Text(" ").font(.caption2)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(10)
        }
        .cardSurface()
        .contentShape(RoundedRectangle(cornerRadius: Theme.cardRadius, style: .continuous))
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder private var stageBadge: some View {
        switch store.stage(of: plant) {
        case .ready:
            EmptyView()
        case .identifying:
            badge("sparkle.magnifyingglass", tint: Theme.flora, pulsing: true)
        case .writing:
            badge("wand.and.stars", tint: Theme.flora, pulsing: true)
        case .toCheck:
            badge("questionmark", tint: .orange)
        case .notAPlant:
            badge("leaf.arrow.triangle.circlepath", tint: .orange)
        case .careFailed:
            badge("exclamationmark", tint: .orange)
        }
    }

    private func badge(_ symbol: String, tint: Color, pulsing: Bool = false) -> some View {
        Image(systemName: symbol)
            .font(.caption.weight(.bold))
            .foregroundStyle(tint)
            .symbolEffect(.pulse, options: .repeating, isActive: pulsing)
            .frame(width: 28, height: 28)
            .background(.ultraThinMaterial, in: Circle())
    }
}

/// The plant's own photo, or failing that its species' picture.
struct PlantPhoto: View {
    let plant: HousePlant

    @Environment(HousePlantStore.self) private var store
    @State private var image: UIImage?

    var body: some View {
        Group {
            if let image {
                Image(uiImage: image).resizable().aspectRatio(contentMode: .fill)
            } else {
                let species = store.species(of: plant)
                RemoteImage(urlString: species?.referenceThumbURLString ?? species?.referenceImageURLString,
                            symbol: "leaf.fill", tint: Theme.flora)
            }
        }
        .task(id: plant.photoRelativePath) {
            guard let url = store.photoURL(plant.photoRelativePath) else { return }
            image = await Task.detached(priority: .userInitiated) { UIImage(contentsOfFile: url.path) }.value
        }
    }
}

/// "4× / mois" with a drop: the waterings of a month.
struct WaterCount: View {
    let count: Int
    var compact = false

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 3) {
            Image(systemName: "drop.fill")
                .foregroundStyle(Color.blue.opacity(0.8))
            Text("\(count)×")
                .font((compact ? Font.subheadline : Font.title2).weight(.bold).monospacedDigit())
            Text("/ mois")
                .font(compact ? .caption2 : .caption)
                .foregroundStyle(.secondary)
        }
        .font(compact ? .caption : .title3)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(count) arrosages par mois")
    }
}

/// Light from one sun (shade) to four (full sun).
struct LightGauge: View {
    let light: PlantLight
    var size: CGFloat = 14

    var body: some View {
        HStack(spacing: 1) {
            ForEach(1...4, id: \.self) { step in
                Image(systemName: "sun.max.fill")
                    .font(.system(size: size, weight: .semibold))
                    .foregroundStyle(step <= light.level ? Theme.treasure : Color.primary.opacity(0.12))
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(light.frenchLabel)
    }
}

/// The camera, full screen, to add a plant. The photo goes through the same
/// queue as any capture, so the plant is identified and joins the collection.
struct PlantCaptureCover: View {
    let onCaptured: (Sighting) -> Void

    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Button {
                    dismiss()
                } label: {
                    Image(systemName: "xmark")
                        .font(.headline)
                        .foregroundStyle(.white)
                        .frame(width: 40, height: 40)
                        .background(.white.opacity(0.15), in: Circle())
                }
                .accessibilityLabel("Fermer")
                Spacer()
                Image(systemName: "house.fill")
                    .font(.headline)
                    .foregroundStyle(.white.opacity(0.8))
                    .accessibilityHidden(true)
                Spacer()
                Color.clear.frame(width: 40, height: 40)
            }
            .padding(.horizontal)
            .padding(.vertical, 8)
            CaptureView(isVisible: true, onCaptured: onCaptured)
        }
        .background(Color.black.ignoresSafeArea())
    }
}
