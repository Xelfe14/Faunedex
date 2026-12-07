import SwiftUI
import FlaunedexCore

/// A recipe told out loud. The cook taps the microphone and describes what
/// they just made; Gemini writes the recipe, and asks back only what it can't
/// do without. Its questions are read aloud, and answered the same way.
struct RecipeDictationView: View {
    @Environment(RecipeStore.self) private var store

    @State private var recorder = AudioRecorder()
    @State private var speaker = QuestionSpeaker()
    /// Remembered: a cook who prefers silence shouldn't have to ask twice.
    @AppStorage("dictationSpeaks") private var speaks = true

    @State private var exchanges: [DictationExchange]
    @State private var draft: RecipeDraft?
    @State private var sending = false
    @State private var errorMessage: String?
    /// The message that failed, so it can be sent again as it was.
    @State private var unsent: RecipeDictation.Message?
    @State private var typing = false
    @State private var typed = ""
    @State private var saving = false
    @State private var saved: Recipe?

    @FocusState private var fieldFocused: Bool

    init(exchanges: [DictationExchange] = [], draft: RecipeDraft? = nil) {
        _exchanges = State(initialValue: exchanges)
        _draft = State(initialValue: draft)
    }

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    if exchanges.isEmpty && !sending {
                        howItWorks
                    }
                    ForEach(exchanges) { exchange in
                        CookBubble(text: exchange.said)
                        ForEach(Array(exchange.questions.enumerated()), id: \.offset) { _, question in
                            QuestionBubble(text: question) { speaker.say(question) }
                        }
                    }
                    if sending {
                        TypingIndicator(tint: Theme.cuisine)
                    }
                    if let errorMessage {
                        Label(errorMessage, systemImage: "exclamationmark.triangle")
                            .font(.footnote)
                            .foregroundStyle(.orange)
                        if let unsent {
                            Button {
                                send(unsent)
                            } label: {
                                Label("Renvoyer", systemImage: "arrow.clockwise")
                                    .font(.footnote.weight(.semibold))
                            }
                        }
                    }
                    if let draft, !sending {
                        DraftPreview(draft: draft)
                            .transition(.move(edge: .bottom).combined(with: .opacity))
                    }
                }
                .padding()
                Color.clear.frame(height: 1).id("end")
            }
            .scrollDismissesKeyboard(.interactively)
            .onChange(of: exchanges.count) { _, _ in
                withAnimation { proxy.scrollTo("end", anchor: .bottom) }
            }
            .onChange(of: sending) { _, _ in
                withAnimation { proxy.scrollTo("end", anchor: .bottom) }
            }
        }
        .canvasBackground()
        .safeAreaInset(edge: .bottom) { controls }
        .navigationTitle(draft?.title ?? "Dicter")
        .navigationBarTitleDisplayMode(.inline)
        .tint(Theme.cuisine)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    speaks.toggle()
                    if !speaks { speaker.stop() }
                } label: {
                    Image(systemName: speaks ? "speaker.wave.2.fill" : "speaker.slash.fill")
                        .contentTransition(.symbolEffect(.replace))
                }
                .accessibilityLabel(speaks ? "Ne plus lire les questions" : "Lire les questions à voix haute")
            }
            if !exchanges.isEmpty {
                ToolbarItem(placement: .topBarLeading) {
                    Button {
                        restart()
                    } label: {
                        Image(systemName: "arrow.counterclockwise")
                    }
                    .accessibilityLabel("Recommencer")
                    .disabled(sending || recorder.isRecording)
                }
            }
        }
        .onChange(of: recorder.reachedLimit) { _, reached in
            if reached { finishRecording() }
        }
        .onDisappear {
            speaker.stop()
            if recorder.isRecording { _ = recorder.stop() }
        }
        .navigationDestination(item: $saved) { recipe in
            RecipeDetailView(recipe: recipe)
        }
    }

    /// You speak, it writes: the ingredients, then the steps.
    private var howItWorks: some View {
        HStack(spacing: 14) {
            Image(systemName: "waveform")
            Image(systemName: "arrow.right").font(.title3).foregroundStyle(.tertiary)
            Image(systemName: "list.bullet")
            Image(systemName: "plus").font(.title3).foregroundStyle(.tertiary)
            Image(systemName: "list.number")
        }
        .font(.system(size: 34, weight: .light))
        .foregroundStyle(Theme.cuisine)
        .symbolEffect(.pulse, options: .repeating.speed(0.4))
        .frame(maxWidth: .infinity)
        .padding(.top, 56)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Racontez la recette : ingrédients, puis étapes")
    }

    // MARK: Controls

    private var controls: some View {
        VStack(spacing: 10) {
            if let draft, !sending, !recorder.isRecording {
                Button {
                    save(draft)
                } label: {
                    HStack {
                        if saving { ProgressView().tint(.white) }
                        Label("Enregistrer", systemImage: "checkmark")
                    }
                    .font(.headline)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 6)
                }
                .buttonStyle(.borderedProminent)
                .disabled(saving)
            }
            if typing {
                HStack(alignment: .bottom, spacing: 8) {
                    Button {
                        typing = false
                    } label: {
                        Image(systemName: "mic.fill").font(.title3)
                    }
                    .accessibilityLabel("Parler")
                    TextField(exchanges.isEmpty ? "Ingrédients, étapes…" : "Ta réponse…", text: $typed, axis: .vertical)
                        .lineLimit(1...5)
                        .focused($fieldFocused)
                        .padding(.horizontal, 12).padding(.vertical, 9)
                        .background(Theme.surface, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                    Button(action: sendTyped) {
                        Image(systemName: "arrow.up.circle.fill").font(.system(size: 32))
                    }
                    .disabled(sending || typed.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    .accessibilityLabel("Envoyer")
                }
            } else {
                HStack {
                    Button {
                        typing = true
                        fieldFocused = true
                    } label: {
                        Image(systemName: "keyboard")
                            .font(.title3)
                            .frame(width: 44, height: 44)
                    }
                    .accessibilityLabel("Écrire")
                    .disabled(recorder.isRecording)
                    Spacer()
                    micButton
                    Spacer()
                    Text(recorder.isRecording
                         ? Duration.seconds(recorder.elapsed).formatted(.time(pattern: .minuteSecond))
                         : "")
                        .font(.footnote.monospacedDigit())
                        .foregroundStyle(.secondary)
                        .frame(width: 44)
                }
            }
        }
        .padding(.horizontal)
        .padding(.vertical, 10)
        .background(.bar)
    }

    private var micButton: some View {
        Button(action: toggleRecording) {
            ZStack {
                Circle()
                    .fill((recorder.isRecording ? Color.red : Theme.cuisine).opacity(0.18))
                    .frame(width: 92, height: 92)
                    .scaleEffect(recorder.isRecording ? 1 + recorder.level * 0.45 : 1)
                    .animation(.easeOut(duration: 0.12), value: recorder.level)
                Circle()
                    .fill(recorder.isRecording ? Color.red : Theme.cuisine)
                    .frame(width: 68, height: 68)
                Image(systemName: recorder.isRecording ? "stop.fill" : "mic.fill")
                    .font(.system(size: 26, weight: .semibold))
                    .foregroundStyle(.white)
                    .contentTransition(.symbolEffect(.replace))
            }
        }
        .buttonStyle(.plain)
        .disabled(sending || !store.hasGeminiKey)
        .opacity(sending || !store.hasGeminiKey ? 0.4 : 1)
        .sensoryFeedback(.start, trigger: recorder.isRecording)
        .accessibilityLabel(recorder.isRecording ? "Arrêter et envoyer" : "Parler")
    }

    // MARK: Actions

    private func toggleRecording() {
        if recorder.isRecording {
            finishRecording()
            return
        }
        speaker.stop()
        errorMessage = nil
        Task {
            do {
                try await recorder.start()
            } catch {
                errorMessage = (error as? LocalizedError)?.errorDescription ?? AudioRecorder.RecorderError.failed.errorDescription
            }
        }
    }

    private func finishRecording() {
        guard let audio = recorder.stop() else { return }
        send(.audio(base64: audio.base64EncodedString(), mimeType: AudioRecorder.mimeType))
    }

    private func sendTyped() {
        let text = typed.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        typed = ""
        send(.text(text))
    }

    private func send(_ message: RecipeDictation.Message) {
        sending = true
        errorMessage = nil
        unsent = nil
        speaker.stop()
        Task {
            defer { sending = false }
            do {
                let result = try await store.dictate(message, after: exchanges)
                var said = result.transcription
                if said.isEmpty, case .text(let text) = message { said = text }
                withAnimation {
                    exchanges.append(DictationExchange(said: said.isEmpty ? "…" : said, questions: result.questions))
                    if let recipe = result.recipe { draft = recipe }
                }
                if speaks, !result.questions.isEmpty {
                    speaker.say(result.questions.joined(separator: " "))
                }
            } catch {
                errorMessage = (error as? LocalizedError)?.errorDescription ?? RecipeStore.frenchMessage(for: error)
                unsent = message
            }
        }
    }

    private func save(_ draft: RecipeDraft) {
        saving = true
        Task {
            let recipe = await store.saveDictated(draft, said: exchanges)
            saving = false
            restart()
            saved = recipe
        }
    }

    private func restart() {
        speaker.stop()
        withAnimation {
            exchanges = []
            draft = nil
            errorMessage = nil
            unsent = nil
        }
    }
}

/// What the cook said, as heard.
private struct CookBubble: View {
    let text: String

    var body: some View {
        HStack {
            Spacer(minLength: 48)
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Image(systemName: "waveform").font(.caption)
                Text(text).font(.subheadline)
            }
            .foregroundStyle(.white)
            .padding(.horizontal, 12).padding(.vertical, 9)
            .background(Theme.cuisine, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        }
    }
}

/// A question from the model. A tap reads it again.
private struct QuestionBubble: View {
    let text: String
    let replay: () -> Void

    var body: some View {
        Button(action: replay) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Image(systemName: "questionmark.bubble.fill")
                    .foregroundStyle(Theme.cuisine)
                Text(text)
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(.primary)
                    .multilineTextAlignment(.leading)
            }
            .padding(.horizontal, 12).padding(.vertical, 9)
            .background(Theme.surface, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .strokeBorder(Theme.cuisine.opacity(0.25), lineWidth: 1)
            )
        }
        .buttonStyle(.plain)
        .padding(.trailing, 24)
        .accessibilityHint("Touchez pour réécouter")
    }
}

/// The recipe as written so far: what to buy, then what to do.
private struct DraftPreview: View {
    let draft: RecipeDraft

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(draft.title)
                .font(Theme.display(22))
            HStack(spacing: 14) {
                if let servings = draft.servings {
                    Label("\(servings)", systemImage: "person.2.fill")
                }
                let minutes = (draft.prepMinutes ?? 0) + (draft.cookMinutes ?? 0)
                if minutes > 0 {
                    Label(Formatting.duration(minutes: minutes), systemImage: "timer")
                }
                Label("\(draft.ingredients.count)", systemImage: "basket.fill")
                Label("\(draft.steps.count)", systemImage: "list.number")
            }
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(Theme.cuisine)

            VStack(alignment: .leading, spacing: 6) {
                ForEach(draft.ingredients) { ingredient in
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Circle().fill(Theme.cuisine).frame(width: 5, height: 5)
                        Text(ingredient.displayLine).font(.subheadline)
                    }
                }
            }
            Divider()
            VStack(alignment: .leading, spacing: 10) {
                ForEach(Array(draft.steps.enumerated()), id: \.offset) { index, step in
                    HStack(alignment: .firstTextBaseline, spacing: 10) {
                        Text("\(index + 1)")
                            .font(.subheadline.weight(.bold).monospacedDigit())
                            .foregroundStyle(Theme.cuisine)
                        Text(step.text).font(.subheadline)
                    }
                }
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .cardSurface()
    }
}
