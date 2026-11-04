import SwiftUI
import UIKit
import WTCore
import WTDesignSystem

private enum VoicePhase: Equatable {
    case idle
    case recording
    case willCancel
}

struct HomeScreen: View {
    var resetID: Int = 0
    var onOpenPlan: (Itinerary) -> Void
    var onPlanCreated: (Itinerary) -> Void = { _ in }

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.locale) private var locale
    @State private var draft = ""
    @State private var turns: [ChatTurn] = []
    @State private var planning = false
    @State private var catalog: [CatalogPlace] = []
    @State private var requestID = 0
    @FocusState private var composerFocused: Bool
    @State private var keyboardUp = false
    @State private var promptsShown = true
    @State private var voiceMode = false
    /// Keeps the text field mounted while the keyboard finishes dismissing.
    @State private var retainingField = false
    @State private var voicePhase: VoicePhase = .idle
    @State private var voiceNote: String?
    @State private var holdOpen = false
    @State private var speechEpoch = 0
    @State private var speech = SpeechCapture()
    @Environment(\.scenePhase) private var scenePhase

    private var asksInChinese: Bool {
        locale.language.languageCode == .chinese
    }

    var body: some View {
        ZStack {
            VStack(spacing: 0) {
                Group {
                    if turns.isEmpty && !planning {
                        Color.clear
                    } else {
                        transcript
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .contentShape(Rectangle())
                .simultaneousGesture(TapGesture().onEnded { dismissKeyboard() })

                if turns.isEmpty && !planning {
                    suggestionCards
                        .padding(.horizontal, 20)
                        .padding(.bottom, keyboardUp ? 12 : 36)
                    promptChips
                        .opacity(promptsShown ? 1 : 0)
                        .frame(height: promptsShown ? 38 : 0, alignment: .top)
                        .clipped()
                        .allowsHitTesting(promptsShown && voicePhase == .idle)
                        .accessibilityHidden(!promptsShown || voicePhase != .idle)
                        .animation(reduceMotion ? nil : .easeOut(duration: 0.1), value: promptsShown)
                }

                composer
            }

            if turns.isEmpty && !planning {
                Text(asksInChinese ? "今日想去邊？" : "Where do you want to go?")
                    .font(.title2.bold())
                    .foregroundStyle(Theme.textPrimary)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 32)
                    .padding(.top, 96)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                    .opacity(keyboardUp ? 0 : 1)
                    .allowsHitTesting(false)
            }
        }
        .overlay(alignment: .bottom) {
            if let voiceNote, voicePhase == .idle {
                Text(voiceNote)
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(.white)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 11)
                    .background(Color(white: 0.43), in: Capsule())
                    .padding(.horizontal, 24)
                    .padding(.bottom, 48)
                    .allowsHitTesting(false)
            }
        }
        .background(Theme.background.ignoresSafeArea())
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillChangeFrameNotification)) { note in
            guard let frame = note.userInfo?[UIResponder.keyboardFrameEndUserInfoKey] as? CGRect else { return }
            let duration = note.userInfo?[UIResponder.keyboardAnimationDurationUserInfoKey] as? Double ?? 0.25
            let curve = note.userInfo?[UIResponder.keyboardAnimationCurveUserInfoKey] as? Int ?? 7
            let up = frame.minY < UIScreen.main.bounds.height - 1
            setPromptsShown(!up && voicePhase == .idle)
            let animation = keyboardAnimation(duration: duration, curveValue: curve)
            if let animation, !retainingField, !voiceMode {
                withAnimation(animation) { keyboardUp = up }
            } else {
                var transaction = Transaction()
                transaction.disablesAnimations = true
                withTransaction(transaction) { keyboardUp = up }
            }
        }
        .onChange(of: composerFocused) { _, focused in
            if focused { setPromptsShown(false) }
        }
        .onChange(of: voicePhase) { _, phase in
            if phase != .idle {
                setPromptsShown(false)
            } else if !keyboardUp, !composerFocused {
                setPromptsShown(true)
            }
        }
        .task {
            if catalog.isEmpty { catalog = PlaceCatalog.load() }
        }
        .onChange(of: resetID) { _, _ in
            requestID += 1
            draft = ""
            turns = []
            planning = false
            composerFocused = false
            discardVoice()
        }
        .onChange(of: scenePhase) { _, phase in
            if phase != .active { cancelHold() }
        }
        .onDisappear(perform: cancelHold)
    }

    private var suggestionCards: some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(suggestions, id: \.self) { suggestion in
                HStack(spacing: 0) {
                    Button {
                        send(suggestion)
                    } label: {
                        Text(suggestion)
                            .font(.subheadline)
                            .foregroundStyle(Theme.textPrimary)
                            .multilineTextAlignment(.leading)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 7)
                            .background(Theme.surface, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    }
                    .buttonStyle(SoftPress())
                    .disabled(planning)
                    Spacer(minLength: 0)
                }
            }
        }
    }

    private var promptChips: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(prompts, id: \.self) { prompt in
                    Button {
                        paste(prompt)
                    } label: {
                        Text(prompt)
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(Theme.textPrimary)
                            .padding(.horizontal, 14)
                            .frame(height: 32)
                            .background(Theme.surface, in: Capsule())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(prompt)
                    .accessibilityHint(asksInChinese ? "貼到輸入框" : "Pastes into the message")
                }
            }
            .padding(.horizontal, 16)
        }
        .padding(.bottom, 6)
    }

    private var transcript: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 16) {
                    ForEach(turns) { turn in
                        turnView(turn)
                    }
                    if planning {
                        HStack(spacing: 8) {
                            ProgressView()
                            Text(asksInChinese ? "排緊路線…" : "Planning the route…")
                                .font(.subheadline)
                                .foregroundStyle(Theme.textSecondary)
                        }
                        .accessibilityLabel(asksInChinese ? "排緊路線" : "Planning the route")
                    }
                    Color.clear.frame(height: 1).id("bottom")
                }
                .padding(.horizontal, 20)
                .padding(.top, 8)
                .padding(.bottom, 12)
            }
            .scrollDismissesKeyboard(.interactively)
            .scrollContentBackground(.hidden)
            .background(Theme.background)
            .simultaneousGesture(TapGesture().onEnded { dismissKeyboard() })
            .onChange(of: turns.count) { _, _ in scroll(proxy) }
            .onChange(of: planning) { _, _ in scroll(proxy) }
        }
    }

    private func turnView(_ turn: ChatTurn) -> some View {
        VStack(alignment: turn.role == .user ? .trailing : .leading, spacing: 10) {
            HStack {
                if turn.role == .user { Spacer(minLength: 48) }
                Text(turn.text)
                    .font(.body)
                    .foregroundStyle(Theme.textPrimary)
                    .lineSpacing(3)
                    .multilineTextAlignment(.leading)
                    .padding(.horizontal, turn.role == .user ? 14 : 0)
                    .padding(.vertical, turn.role == .user ? 10 : 0)
                    .background {
                        if turn.role == .user {
                            RoundedRectangle(cornerRadius: 18, style: .continuous)
                                .fill(Theme.brandSubtle)
                        }
                    }
                if turn.role == .assistant { Spacer(minLength: 28) }
            }
            .frame(maxWidth: .infinity, alignment: turn.role == .user ? .trailing : .leading)
            if let plan = turn.plan {
                planCard(plan)
            }
        }
    }

    private func planCard(_ plan: Itinerary) -> some View {
        let chinese = Self.usesChinese(plan, localeChinese: asksInChinese)
        return Button {
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
            onOpenPlan(plan)
        } label: {
            VStack(alignment: .leading, spacing: 8) {
                HStack(alignment: .firstTextBaseline) {
                    Text(plan.title)
                        .font(.headline)
                        .foregroundStyle(Theme.textPrimary)
                        .multilineTextAlignment(.leading)
                    Spacer(minLength: 8)
                    Image(systemName: "map")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Theme.brand)
                }
                Text(Self.meta(plan, chinese: chinese))
                    .font(.subheadline)
                    .foregroundStyle(Theme.textSecondary)
                Text(Self.routeLine(plan, chinese: chinese))
                    .font(.subheadline)
                    .foregroundStyle(Theme.textPrimary)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
                Text(chinese ? "在地圖查看" : "See on map")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Theme.brandText)
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Theme.surface, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
            .softShadow()
        }
        .buttonStyle(SoftPress())
        .accessibilityLabel("\(plan.title). \(Self.routeLine(plan, chinese: chinese))")
        .accessibilityHint(chinese ? "在地圖打開這條路線" : "Opens this route on the map")
    }

    private var composer: some View {
        VStack(spacing: 0) {
            if voicePhase != .idle {
                Text(holdHint)
                    .font(.body)
                    .foregroundStyle(voicePhase == .willCancel ? voiceCancel : voiceHint)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: .infinity)
                    .padding(.horizontal, 24)
                    .padding(.bottom, 14)
                    .allowsHitTesting(false)
            }
            composerBar
        }
        .frame(maxWidth: .infinity)
        .background(Theme.background)
        .animation(reduceMotion ? nil : .smooth(duration: 0.18), value: voicePhase)
    }

    /// Tall multiline layout only while typing with the keyboard. Voice mode stays a single 54pt bar.
    private var composerExpanded: Bool {
        keyboardUp && !voiceMode
    }

    private var composerBar: some View {
        ZStack {
            if !voiceMode || retainingField {
                typingComposer
                    .opacity(voiceMode ? 0 : 1)
                    .disabled(voiceMode)
                    .allowsHitTesting(!voiceMode)
                    .accessibilityHidden(voiceMode)
            }
            if voiceMode {
                voiceComposer
            }
        }
        .frame(minHeight: composerExpanded ? 0 : 54)
        .frame(height: voiceMode ? 54 : nil)
        .clipped()
        .background(Theme.surface, in: RoundedRectangle(cornerRadius: 27, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 27, style: .continuous)
                .stroke(Theme.separator, lineWidth: 1)
        }
        .padding(.horizontal, 16)
        .padding(.bottom, composerExpanded ? 10 : 8)
    }

    private var typingComposer: some View {
        HStack(alignment: composerExpanded ? .bottom : .center, spacing: 0) {
            composerField
                .padding(.leading, 18)
                .padding(.trailing, 4)
                .padding(.top, composerExpanded ? 14 : 0)
                .padding(.bottom, composerExpanded ? 12 : 0)
                .frame(maxWidth: .infinity, minHeight: composerExpanded ? 76 : nil, alignment: .topLeading)
            HStack(spacing: 0) {
                micButton
                sendButton
                    .opacity(composerExpanded ? 1 : 0)
                    .frame(width: composerExpanded ? 40 : 0, height: 40, alignment: .center)
                    .allowsHitTesting(composerExpanded)
                    .accessibilityHidden(!composerExpanded)
            }
            .padding(.trailing, 10)
            .padding(.bottom, composerExpanded ? 8 : 0)
        }
    }

    private var voiceComposer: some View {
        ZStack {
            if voicePhase == .idle {
                Text(asksInChinese ? "按住說話" : "Hold to speak")
                    .font(.body.weight(.semibold))
                    .foregroundStyle(Theme.textPrimary)
                    .lineLimit(1)
                    .padding(.horizontal, 48)
                    .frame(maxWidth: .infinity, minHeight: 54)
                    .opacity(planning ? 0.45 : 1)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            } else {
                VoiceWaveform(levels: speech.levels)
                    .padding(.horizontal, 36)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
            HStack(spacing: 0) {
                Color.clear
                    .frame(maxWidth: .infinity, minHeight: 54)
                    .overlay {
                        PressDrag(
                            onBegan: beginHold,
                            onMove: updateHold,
                            onEnded: { translation, cancelled in
                                finishHold(translation: translation, cancelled: cancelled, feedback: true)
                            }
                        )
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .accessibilityHidden(true)
                    }
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(voicePhase == .idle ? (asksInChinese ? "按住說話" : "Hold to speak") : holdHint)
                    .accessibilityValue(speech.transcript)
                    .accessibilityHint(asksInChinese ? "按住講，鬆開發送，向上滑取消" : "Hold to talk. Release to send. Swipe up to cancel.")
                    .accessibilityAddTraits(.isButton)
                    .accessibilityAction(.default) { toggleHoldForAccessibility() }
                    .accessibilityAction(named: Text(asksInChinese ? "取消" : "Cancel")) { cancelHold() }
                if voicePhase == .idle {
                    keyboardButton
                        .padding(.leading, 4)
                        .padding(.trailing, 10)
                }
            }
        }
        .frame(minHeight: 54)
    }

    private var voiceHint: Color { Color(white: 0.64) }
    private var voiceCancel: Color { Color(red: 0.98, green: 0.36, blue: 0.42) }

    private var holdHint: String {
        if voicePhase == .willCancel {
            return asksInChinese ? "鬆開取消" : "Release to cancel"
        }
        if voicePhase == .recording, !holdOpen {
            return asksInChinese ? "聽緊…" : "Listening…"
        }
        return asksInChinese ? "鬆開發送 · 上滑取消" : "Release to send · Swipe up to cancel"
    }

    private var composerField: some View {
        TextField(
            asksInChinese ? "講下想點行" : "Describe the walk you want",
            text: $draft,
            axis: .vertical
        )
        .font(.body)
        .lineLimit(composerExpanded ? 1...6 : 1...1)
        .focused($composerFocused)
    }

    private var micButton: some View {
        Image(systemName: "mic")
            .font(.body.weight(.medium))
            .foregroundStyle(Theme.textPrimary)
            .frame(width: 32, height: 32)
            .overlay(MicControl(action: enterVoiceMode))
            .opacity(planning ? 0.45 : 1)
            .allowsHitTesting(!planning)
            .accessibilityLabel(asksInChinese ? "語音輸入" : "Voice input")
            .accessibilityHint(asksInChinese ? "切換到按住說話" : "Switches to hold to speak")
            .accessibilityAddTraits(.isButton)
            .accessibilityAction(.default, enterVoiceMode)
    }

    private var keyboardButton: some View {
        Button(action: exitVoiceMode) {
            Image(systemName: "keyboard")
                .font(.body.weight(.medium))
                .foregroundStyle(Theme.textPrimary)
                .frame(width: 32, height: 32)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(asksInChinese ? "鍵盤" : "Keyboard")
        .accessibilityHint(asksInChinese ? "返回打字" : "Back to typing")
    }

    private var sendButton: some View {
        Button {
            send(draft)
        } label: {
            Image(systemName: "arrow.up")
                .font(.body.weight(.bold))
                .foregroundStyle(.white)
                .frame(width: 32, height: 32)
                .background(canSend ? Theme.brand : Theme.separator, in: Circle())
        }
        .buttonStyle(.plain)
        .disabled(!canSend)
        .accessibilityLabel(asksInChinese ? "送出" : "Send")
    }

    private func showVoiceNote(_ message: String) {
        voiceNote = message
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(2.6))
            if voiceNote == message { voiceNote = nil }
        }
    }

    /// Prompt chips use their own short fade, so they are not dragged along the keyboard animation.
    private func setPromptsShown(_ shown: Bool) {
        guard promptsShown != shown else { return }
        var transaction = Transaction(animation: reduceMotion ? nil : .easeOut(duration: 0.1))
        withTransaction(transaction) { promptsShown = shown }
    }

    private func keyboardAnimation(duration: Double, curveValue: Int) -> Animation? {
        guard !reduceMotion, duration > 0.01 else { return nil }
        switch curveValue {
        case UIView.AnimationCurve.easeIn.rawValue:
            return .easeIn(duration: duration)
        case UIView.AnimationCurve.easeOut.rawValue:
            return .easeOut(duration: duration)
        case UIView.AnimationCurve.linear.rawValue:
            return .linear(duration: duration)
        case UIView.AnimationCurve.easeInOut.rawValue:
            return .easeInOut(duration: duration)
        default:
            // Same curve UIKit uses for the keyboard, so the dock stays glued to it.
            return .timingCurve(0.32, 0.72, 0, 1, duration: duration)
        }
    }

    private func dismissKeyboard() {
        guard composerFocused else { return }
        composerFocused = false
    }

    private func enterVoiceMode() {
        guard !planning, !voiceMode, !retainingField else { return }
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        voiceNote = nil
        guard keyboardUp || composerFocused else {
            voiceMode = true
            return
        }
        // The mic's touch handler must return before the focused field is removed.
        // Resigning and deleting it together, while the keyboard is up, drops the
        // composer behind the keyboard.
        retainingField = true
        DispatchQueue.main.async {
            guard retainingField else { return }
            composerFocused = false
            UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
            var transaction = Transaction()
            transaction.disablesAnimations = true
            withTransaction(transaction) {
                voiceMode = true
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) {
                retainingField = false
            }
        }
    }

    private func exitVoiceMode() {
        let recording = voicePhase != .idle || holdOpen
        holdOpen = false
        voicePhase = .idle
        voiceMode = false
        retainingField = false
        voiceNote = nil
        if recording {
            speechEpoch += 1
            speech.enqueue { self.speech.cancel() }
        }
        composerFocused = true
    }

    private func discardVoice() {
        holdOpen = false
        voicePhase = .idle
        voiceMode = false
        retainingField = false
        voiceNote = nil
        speechEpoch += 1
        speech.enqueue { self.speech.cancel() }
    }

    private func cancelHold() {
        finishHold(translation: -56, cancelled: true, feedback: false)
    }

    private func toggleHoldForAccessibility() {
        if voicePhase == .idle {
            beginHold()
        } else {
            finishHold(translation: 0, cancelled: false, feedback: true)
        }
    }

    private func beginHold() {
        guard !planning, voicePhase == .idle, !holdOpen else { return }
        voiceNote = nil
        holdOpen = true
        voicePhase = .recording
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
        if catalog.isEmpty { catalog = PlaceCatalog.load() }
        let hints = speechHints
        let chinese = asksInChinese
        let speechLocale = locale
        let epoch = speechEpoch
        let denied = asksInChinese
            ? "請允許麥克風同語音識別"
            : "Allow the microphone and speech recognition to speak a route."
        let unavailable = asksInChinese
            ? "而家用唔到語音識別"
            : "Speech recognition isn't available right now."
        speech.enqueue {
            let allowed = await self.speech.authorize()
            guard epoch == self.speechEpoch else { return }
            guard allowed else {
                self.voicePhase = .idle
                self.holdOpen = false
                self.showVoiceNote(denied)
                return
            }
            guard self.holdOpen else { return }
            do {
                try self.speech.start(chinese: chinese, locale: speechLocale, hints: hints)
            } catch {
                guard epoch == self.speechEpoch else { return }
                self.voicePhase = .idle
                self.holdOpen = false
                self.showVoiceNote(unavailable)
                return
            }
            guard epoch == self.speechEpoch else {
                self.speech.cancel()
                return
            }
        }
    }

    private func updateHold(_ translation: CGFloat) {
        guard holdOpen else { return }
        let cancel = translation < -56
        if cancel, voicePhase == .recording {
            voicePhase = .willCancel
            UIImpactFeedbackGenerator(style: .rigid).impactOccurred()
        } else if !cancel, voicePhase == .willCancel {
            voicePhase = .recording
            UIImpactFeedbackGenerator(style: .soft).impactOccurred()
        }
    }

    private func finishHold(translation: CGFloat, cancelled: Bool, feedback: Bool) {
        guard holdOpen else { return }
        let shouldCancel = cancelled || translation < -56
        holdOpen = false
        if shouldCancel {
            voicePhase = .idle
        }
        let epoch = speechEpoch
        let missed = asksInChinese ? "未偵測到說話，請再試一次" : "No speech detected, please try again"
        speech.enqueue {
            if shouldCancel {
                self.speech.cancel()
                if feedback {
                    UINotificationFeedbackGenerator().notificationOccurred(.warning)
                }
                return
            }
            let listened = self.speech.didListen
            let text = await self.speech.stop()
            guard epoch == self.speechEpoch else {
                self.voicePhase = .idle
                return
            }
            self.voicePhase = .idle
            let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else {
                if listened {
                    self.showVoiceNote(missed)
                    UINotificationFeedbackGenerator().notificationOccurred(.warning)
                }
                return
            }
            self.send(trimmed)
        }
    }

    private var speechHints: [String] {
        catalog.prefix(80).flatMap { place in
            asksInChinese ? [place.nameZh, place.nameEn] : [place.nameEn]
        }
    }

    private var canSend: Bool {
        !draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !planning
    }

    private var suggestions: [String] {
        if asksInChinese {
            ["情侶兩小時，中環", "一家人去赤柱", "旺角影到尖沙咀"]
        } else {
            ["Couple, 2 hours in Central", "Family afternoon in Stanley", "Mong Kok to Tsim Sha Tsui"]
        }
    }

    private var prompts: [String] {
        if asksInChinese {
            ["情侶", "一家人", "兩小時", "美食", "景色", "影相行"]
        } else {
            ["Couple", "Family", "2 hours", "Food", "Views", "Photo walk"]
        }
    }

    private func paste(_ prompt: String) {
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        if voiceMode || holdOpen { exitVoiceMode() }
        let existing = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        draft = existing.isEmpty ? prompt : "\(existing) \(prompt)"
        voiceNote = nil
        composerFocused = true
    }

    private func send(_ raw: String) {
        let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, !planning else { return }
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        voiceNote = nil
        draft = ""
        composerFocused = false
        turns.append(ChatTurn(role: .user, text: text))
        planning = true
        requestID += 1
        let token = requestID
        let history = Self.apiHistory(turns)
        if catalog.isEmpty { catalog = PlaceCatalog.load() }
        let places = catalog
        let configuration = AppConfiguration.load()
        let chinese = asksInChinese || Self.containsChinese(text)
        Task {
            let reply = await OpenRouterPlanner(
                apiKey: configuration.openRouterAPIKey,
                model: configuration.openRouterModel
            ).reply(history: history, catalog: places, chinese: chinese)
            guard token == requestID else { return }
            turns.append(ChatTurn(role: .assistant, text: reply.text, plan: reply.plan))
            planning = false
            if let plan = reply.plan { onPlanCreated(plan) }
        }
    }

    private func scroll(_ proxy: ScrollViewProxy) {
        if reduceMotion {
            proxy.scrollTo("bottom", anchor: .bottom)
        } else {
            withAnimation { proxy.scrollTo("bottom", anchor: .bottom) }
        }
    }

    private static func apiHistory(_ turns: [ChatTurn]) -> [(role: String, text: String)] {
        turns.suffix(8).map { turn in
            var text = turn.text
            if let plan = turn.plan {
                text += "\nstops: " + plan.stops.map(\.id).joined(separator: ", ")
            }
            return (turn.role == .user ? "user" : "assistant", text)
        }
    }

    static func usesChinese(_ plan: Itinerary, localeChinese: Bool) -> Bool {
        containsChinese(plan.title + plan.summary) || localeChinese
    }

    static func routeLine(_ plan: Itinerary, chinese: Bool) -> String {
        plan.stops.map { chinese ? $0.nameZh : $0.nameEn }.joined(separator: " → ")
    }

    static func meta(_ plan: Itinerary, chinese: Bool) -> String {
        let time = duration(plan.durationMin, chinese: chinese)
        let modes = plan.legs.map(\.mode).reduce(into: [String]()) { result, mode in
            if !result.contains(mode) { result.append(mode) }
        }
        let modeText = modes.map { modeName($0, chinese: chinese) }.joined(separator: chinese ? "＋" : " + ")
        return modeText.isEmpty ? time : "\(time) · \(modeText)"
    }

    static func containsChinese(_ text: String) -> Bool {
        text.unicodeScalars.contains { (0x4E00...0x9FFF).contains($0.value) }
    }

    private static func duration(_ minutes: Int, chinese: Bool) -> String {
        let hours = minutes / 60
        let remainder = minutes % 60
        if chinese {
            if hours > 0, remainder > 0 { return "\(hours)小時\(remainder)分鐘" }
            if hours > 0 { return "\(hours)小時" }
            return "\(remainder)分鐘"
        }
        if hours > 0, remainder > 0 { return "\(hours)h \(remainder)m" }
        if hours > 0 { return "\(hours)h" }
        return "\(remainder) min"
    }

    private static func modeName(_ mode: String, chinese: Bool) -> String {
        switch mode {
        case "mtr": chinese ? "港鐵" : "MTR"
        case "bus": chinese ? "巴士" : "Bus"
        default: chinese ? "步行" : "Walk"
        }
    }
}

private struct ChatTurn: Identifiable {
    enum Role { case user, assistant }
    let id = UUID()
    var role: Role
    var text: String
    var plan: Itinerary?
}

private struct VoiceWaveform: View {
    var levels: [CGFloat]

    var body: some View {
        HStack(alignment: .center, spacing: 4) {
            ForEach(levels.indices, id: \.self) { index in
                Capsule()
                    .fill(Color(white: 0.74))
                    .frame(width: 4, height: 4 + levels[index] * 16)
            }
        }
        .frame(maxWidth: .infinity, minHeight: 54)
    }
}

private struct SoftPress: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.98 : 1)
            .animation(.spring(duration: 0.22), value: configuration.isPressed)
    }
}

#Preview {
    HomeScreen(onOpenPlan: { _ in })
}
