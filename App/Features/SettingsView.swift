import SwiftUI
import FlaunedexCore

/// Where the user pastes their API keys (stored in the Keychain) and reads the
/// app's data credits. Only the Gemini key is required.
struct SettingsView: View {
    @Environment(APIKeys.self) private var keys
    @Environment(\.storageMode) private var storageMode

    var body: some View {
        @Bindable var keys = keys
        Form {
            Section {
                Label {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(storageMode.frenchLabel).font(.subheadline.weight(.medium))
                        Text(storageMode.frenchDetail)
                            .font(.caption).foregroundStyle(.secondary)
                    }
                } icon: {
                    Image(systemName: storageMode.symbolName)
                        .foregroundStyle(storageMode == .cloudKit ? Theme.flora : .secondary)
                }
            } header: {
                Text("Sauvegarde")
            }

            Section {
                SecureField("Clé API Gemini", text: $keys.geminiKey)
                    .textInputAutocapitalization(.never).autocorrectionDisabled()
            } header: {
                Label("Gemini", systemImage: "sparkles")
            } footer: {
                Link(destination: URL(string: "https://aistudio.google.com/app/apikey")!) {
                    Label("Google AI Studio", systemImage: "arrow.up.right.square")
                }
            }

            Section {
                SecureField("Jeton IUCN (optionnel)", text: $keys.iucnToken)
                    .textInputAutocapitalization(.never).autocorrectionDisabled()
            } header: {
                Label("IUCN Red List", systemImage: "shield.lefthalf.filled")
            }

            Section {
                SecureField("Clé Xeno-canto (optionnel)", text: $keys.xenoCantoKey)
                    .textInputAutocapitalization(.never).autocorrectionDisabled()
            } header: {
                Label("Xeno-canto", systemImage: "bird")
            }

            Section {
                Label("Google Gemini (\(FlaunedexConfig.geminiModel))", systemImage: "sparkles")
                Label("GBIF · Wikidata", systemImage: "globe.europe.africa")
                Label("Wikipédia · Wikimedia Commons", systemImage: "photo")
                Label("Xeno-canto", systemImage: "waveform")
                Label("ADEME (Impact CO2, Agribalyse 3.2), Licence Ouverte 2.0 · Interfel", systemImage: "leaf")
                Label("L'IA peut se tromper : ne consommez ni ne manipulez jamais une espèce sur cette seule base.",
                      systemImage: "exclamationmark.triangle")
                    .font(.caption).foregroundStyle(.secondary)
            } header: {
                Label("Sources", systemImage: "info.circle")
            }
            .font(.subheadline)
        }
        .navigationTitle("Réglages")
    }
}
