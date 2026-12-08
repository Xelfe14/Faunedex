import SwiftUI
import PhotosUI
import UIKit
import FlaunedexCore

/// The conversation about one plant. A question can carry photos, taken on
/// the spot or picked from the library: "look, the leaves turned yellow".
struct PlantChatView: View {
    let plant: HousePlant

    @Environment(HousePlantStore.self) private var store
    @State private var confirmingClear = false

    private struct Suggestion {
        let symbol: String
        let label: String
        let question: String
    }

    private let suggestions = [
        Suggestion(symbol: "leaf.fill", label: "Feuilles jaunes", question: "Des feuilles jaunissent : que se passe-t-il ?"),
        Suggestion(symbol: "circle.dotted", label: "Taches", question: "Il y a des taches sur les feuilles : qu'est-ce que c'est ?"),
        Suggestion(symbol: "arrow.up.bin.fill", label: "Rempoter ?", question: "Faut-il la rempoter, et quand ?"),
        Suggestion(symbol: "airplane", label: "Vacances", question: "Je pars deux semaines : comment faire pour l'arrosage ?"),
    ]

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    if plant.chat.isEmpty && store.pending[plant.id] == nil {
                        opening
                    }
                    ForEach(plant.chat) { turn in
                        if turn.role == .user {
                            OwnerBubble(text: turn.text, photoNames: plant.photos(of: turn).map(\.name))
                        } else {
                            GardenerBubble(text: turn.text)
                        }
                    }
                    if let outgoing = store.pending[plant.id] {
                        OwnerBubble(text: outgoing.text, photoNames: outgoing.photoNames)
                        TypingIndicator(tint: Theme.flora)
                    }
                    if let error = store.chatErrors[plant.id] {
                        Label(error, systemImage: "exclamationmark.triangle")
                            .font(.footnote)
                            .foregroundStyle(.orange)
                        if let outgoing = store.failed[plant.id] {
                            Button {
                                Task { await store.send(outgoing, about: plant) }
                            } label: {
                                Label("Renvoyer", systemImage: "arrow.clockwise")
                                    .font(.footnote.weight(.semibold))
                            }
                        }
                    }
                }
                .padding()
                Color.clear.frame(height: 1).id("end")
            }
            .scrollDismissesKeyboard(.interactively)
            .onAppear { proxy.scrollTo("end", anchor: .bottom) }
            .onChange(of: plant.chat.count) { _, _ in
                withAnimation { proxy.scrollTo("end", anchor: .bottom) }
            }
            .onChange(of: store.pending[plant.id]) { _, _ in
                withAnimation { proxy.scrollTo("end", anchor: .bottom) }
            }
        }
        .canvasBackground()
        .safeAreaInset(edge: .bottom) { PlantComposer(plant: plant) }
        .navigationTitle(plant.displayName)
        .navigationBarTitleDisplayMode(.inline)
        .tint(Theme.flora)
        .toolbar {
            if !plant.chat.isEmpty {
                ToolbarItem(placement: .topBarTrailing) {
                    Button(role: .destructive) {
                        confirmingClear = true
                    } label: {
                        Image(systemName: "trash")
                    }
                    .accessibilityLabel("Effacer la discussion")
                }
            }
        }
        .confirmationDialog("Effacer la discussion ?", isPresented: $confirmingClear, titleVisibility: .visible) {
            Button("Effacer", role: .destructive) { store.clearConversation(of: plant) }
            Button("Annuler", role: .cancel) {}
        }
    }

    /// The plant, and a few things people ask.
    private var opening: some View {
        VStack(spacing: 18) {
            PlantPhoto(plant: plant)
                .frame(width: 96, height: 96)
                .clipShape(Circle())
                .overlay(Circle().strokeBorder(Theme.flora.opacity(0.3), lineWidth: 2))
            HStack(spacing: 14) {
                Image(systemName: "camera.fill")
                Image(systemName: "plus").font(.caption).foregroundStyle(.tertiary)
                Image(systemName: "text.bubble.fill")
                Image(systemName: "arrow.right").font(.caption).foregroundStyle(.tertiary)
                Image(systemName: "stethoscope")
            }
            .font(.title3)
            .foregroundStyle(Theme.flora)
            .symbolEffect(.pulse, options: .repeating.speed(0.4))
            .accessibilityLabel("Une photo et une question, un diagnostic")
            FlowRow(spacing: 8) {
                ForEach(suggestions, id: \.label) { suggestion in
                    Button {
                        Task { await store.ask(suggestion.question, photos: [], about: plant) }
                    } label: {
                        Label(suggestion.label, systemImage: suggestion.symbol)
                            .font(.footnote.weight(.medium))
                            .padding(.horizontal, 11).padding(.vertical, 7)
                            .background(Theme.flora.opacity(0.12), in: Capsule())
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(Theme.flora)
                    .disabled(!store.hasGeminiKey)
                }
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 24)
    }
}

/// What the owner said, with the photos sent along.
private struct OwnerBubble: View {
    let text: String
    let photoNames: [String]

    var body: some View {
        VStack(alignment: .trailing, spacing: 6) {
            if !photoNames.isEmpty {
                HStack(spacing: 6) {
                    ForEach(photoNames, id: \.self) { name in
                        ChatPhotoThumb(name: name)
                            .frame(width: 92, height: 92)
                            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                    }
                }
            }
            Text(text)
                .font(.subheadline)
                .foregroundStyle(.white)
                .padding(.horizontal, 12).padding(.vertical, 9)
                .background(Theme.flora, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        }
        .frame(maxWidth: .infinity, alignment: .trailing)
        .padding(.leading, 48)
    }
}

/// The gardener's answer, selectable.
private struct GardenerBubble: View {
    let text: String

    var body: some View {
        Text(text)
            .font(.subheadline)
            .textSelection(.enabled)
            .padding(.horizontal, 12).padding(.vertical, 9)
            .background(Theme.surface, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .strokeBorder(Color.primary.opacity(0.06), lineWidth: 1)
            )
            .padding(.trailing, 24)
    }
}

/// A photo of the conversation, from disk.
private struct ChatPhotoThumb: View {
    let name: String

    @Environment(HousePlantStore.self) private var store
    @State private var image: UIImage?

    var body: some View {
        ZStack {
            Theme.flora.opacity(0.12)
            if let image {
                Image(uiImage: image).resizable().aspectRatio(contentMode: .fill)
            } else {
                Image(systemName: "photo").foregroundStyle(Theme.flora.opacity(0.5))
            }
        }
        .task(id: name) {
            guard let url = store.photoURL(name) else { return }
            image = await Task.detached(priority: .userInitiated) { UIImage(contentsOfFile: url.path) }.value
        }
    }
}

/// The question field, with the camera and the library beside it, and the
/// photos about to be sent above it.
private struct PlantComposer: View {
    let plant: HousePlant

    @Environment(HousePlantStore.self) private var store
    @State private var text = ""
    @State private var attached: [Attachment] = []
    @State private var picked: [PhotosPickerItem] = []
    @State private var takingPhoto = false
    @FocusState private var focused: Bool

    struct Attachment: Identifiable {
        let id = UUID()
        let data: Data
        let preview: UIImage
    }

    static let maxPhotos = 3

    private var busy: Bool { store.pending[plant.id] != nil }
    private var canSend: Bool {
        store.hasGeminiKey && !busy
            && (!attached.isEmpty || !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
    }
    private var cameraAvailable: Bool { UIImagePickerController.isSourceTypeAvailable(.camera) }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if !attached.isEmpty {
                HStack(spacing: 8) {
                    ForEach(attached) { attachment in
                        Image(uiImage: attachment.preview)
                            .resizable()
                            .aspectRatio(contentMode: .fill)
                            .frame(width: 58, height: 58)
                            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                            .overlay(alignment: .topTrailing) {
                                Button {
                                    withAnimation { attached.removeAll { $0.id == attachment.id } }
                                } label: {
                                    Image(systemName: "xmark.circle.fill")
                                        .symbolRenderingMode(.palette)
                                        .foregroundStyle(.white, .black.opacity(0.6))
                                }
                                .offset(x: 6, y: -6)
                                .accessibilityLabel("Retirer la photo")
                            }
                            .transition(.scale.combined(with: .opacity))
                    }
                }
                .padding(.top, 6)
            }
            HStack(alignment: .bottom, spacing: 8) {
                if cameraAvailable {
                    Button {
                        takingPhoto = true
                    } label: {
                        Image(systemName: "camera.fill").font(.title3)
                            .frame(width: 34, height: 38)
                    }
                    .disabled(attached.count >= Self.maxPhotos || busy)
                    .accessibilityLabel("Prendre une photo")
                }
                PhotosPicker(selection: $picked, maxSelectionCount: max(1, Self.maxPhotos - attached.count),
                             matching: .images) {
                    Image(systemName: "photo.on.rectangle.angled").font(.title3)
                        .frame(width: 34, height: 38)
                }
                .disabled(attached.count >= Self.maxPhotos || busy)
                .accessibilityLabel("Choisir des photos")
                TextField(store.hasGeminiKey ? "Une question…" : "Clé Gemini : Réglages", text: $text, axis: .vertical)
                    .lineLimit(1...4)
                    .focused($focused)
                    .padding(.horizontal, 12).padding(.vertical, 9)
                    .background(Theme.surface, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                    .disabled(!store.hasGeminiKey)
                Button(action: send) {
                    Image(systemName: "arrow.up.circle.fill").font(.system(size: 32))
                }
                .disabled(!canSend)
                .accessibilityLabel("Envoyer")
            }
        }
        .padding(.horizontal)
        .padding(.vertical, 8)
        .background(.bar)
        .tint(Theme.flora)
        .onChange(of: picked) { _, items in
            guard !items.isEmpty else { return }
            picked = []
            Task {
                for item in items {
                    if let data = try? await item.loadTransferable(type: Data.self) { attach(data) }
                }
            }
        }
        .fullScreenCover(isPresented: $takingPhoto) {
            CameraPicker { data in
                takingPhoto = false
                if let data { attach(data) }
            }
            .ignoresSafeArea()
        }
    }

    private func attach(_ data: Data) {
        guard attached.count < Self.maxPhotos,
              let small = UploadImage.prepare(data, maxPixelSize: 300),
              let preview = UIImage(data: small) else { return }
        withAnimation { attached.append(Attachment(data: data, preview: preview)) }
    }

    private func send() {
        let question = text
        let photos = attached.map(\.data)
        text = ""
        attached = []
        focused = false
        Task { await store.ask(question, photos: photos, about: plant) }
    }
}

/// The system camera, for a photo to send in the conversation.
struct CameraPicker: UIViewControllerRepresentable {
    let done: (Data?) -> Void

    func makeUIViewController(context: Context) -> UIImagePickerController {
        let picker = UIImagePickerController()
        picker.sourceType = .camera
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ controller: UIImagePickerController, context: Context) {}

    func makeCoordinator() -> Coordinator { Coordinator(done: done) }

    final class Coordinator: NSObject, UIImagePickerControllerDelegate, UINavigationControllerDelegate {
        let done: (Data?) -> Void

        init(done: @escaping (Data?) -> Void) {
            self.done = done
        }

        func imagePickerController(_ picker: UIImagePickerController,
                                   didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]) {
            let image = info[.originalImage] as? UIImage
            done(image?.jpegData(compressionQuality: 0.9))
        }

        func imagePickerControllerDidCancel(_ picker: UIImagePickerController) {
            done(nil)
        }
    }
}
