import CoreLocation
import SwiftUI
import UIKit
import WTCore
import WTDesignSystem
import WTTransit

private enum VoicePhase: Equatable {
    case idle
    case recording
    case willCancel
}

/// The AI tab: a Grok-style chat that turns a request into a route.
struct PlannerScreen: View {
    var loadToken: Int = 0
    var seed: ChatSeed = ChatSeed(id: UUID(), messages: [])
    var prompt: PromptSeed?
    var savedPlaces: [String] = []
    var onOpenPlan: (Itinerary) -> Void
    var onConversationChange: (ChatRecord) -> Void = { _ in }
    var onOpenMenu: () -> Void = {}
    var onShowHistory: () -> Void = {}
    var onNewChat: () -> Void = {}
    var onPromptConsumed: () -> Void = {}

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.locale) private var locale
    @State private var draft = ""
    @State private var conversationID = UUID()
    @State private var turns: [ChatMessage] = []
    @State private var planning = false
    @State private var catalog: [CatalogPlace] = []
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
    @State private var locating = false
    @State private var locateGeneration = 0
    @State private var locator = OneShotLocation()
    @State private var brief = PlanBrief()
    @State private var mode: PlannerMode = .chat
    @State private var planStep = 0
    @Environment(\.scenePhase) private var scenePhase

    private var asksInChinese: Bool {
        locale.language.languageCode == .chinese
    }

    var body: some View {
        ZStack {
            VStack(spacing: 0) {
                header
                if mode == .plan {
                    PlanSteps(
                        brief: $brief,
                        step: $planStep,
                        note: $draft,
                        chinese: asksInChinese,
                        planning: planning,
                        onFinish: finishPlan
                    )
                    .transition(.opacity)
                } else {
                    chatBody
                        .transition(.opacity)
                }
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
                    .padding(.bottom, 128)
                    .allowsHitTesting(false)
            }
        }
        .background(Theme.background.ignoresSafeArea())
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillChangeFrameNotification)) { note in
            guard let frame = note.userInfo?[UIResponder.keyboardFrameEndUserInfoKey] as? CGRect else { return }
            let duration = note.userInfo?[UIResponder.keyboardAnimationDurationUserInfoKey] as? Double ?? 0.25
            let curve = note.userInfo?[UIResponder.keyboardAnimationCurveUserInfoKey] as? Int ?? 7
            let up = frame.minY < UIScreen.main.bounds.height - 1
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
            if focused, locating { abandonLocate() }
        }
        .onChange(of: voicePhase) { _, phase in
            setPromptsShown(phase == .idle)
        }
        .task {
            if catalog.isEmpty { catalog = PlaceCatalog.load() }
            await KMBDirectory.shared.prepare()
        }
        .onChange(of: loadToken, initial: true) { previous, token in
            applySeed(resetActivity: previous != token)
        }
        .onChange(of: prompt?.id, initial: true) { _, _ in
            applyPrompt()
        }
        .onChange(of: seed) { _, incoming in
            adoptReply(incoming)
        }
        .onChange(of: scenePhase) { _, phase in
            if phase != .active { cancelHold() }
        }
        .onChange(of: brief.wantsNearby) { _, wants in
            if wants { Task { await locateForBrief() } }
        }
        .onChange(of: mode) { _, next in
            guard next == .plan else { return }
            cancelHold()
            if voiceMode { exitVoiceMode() }
            composerFocused = false
            if locating { abandonLocate() }
        }
        .onDisappear {
            cancelHold()
            abandonLocate()
        }
    }

    private var header: some View {
        XHeader {
            AvatarButton(action: onOpenMenu)
        } center: {
            PlannerModeSwitch(mode: $mode, chinese: asksInChinese)
                .disabled(planning)
        } trailing: {
            if !turns.isEmpty || planning {
                XIconButton("square.and.pencil", label: asksInChinese ? zh("新對話") : "New chat", action: onNewChat)
            }
            XIconButton("clock.arrow.circlepath", label: asksInChinese ? zh("對話紀錄") : "Chat history", action: onShowHistory)
        }
    }

    private var chatBody: some View {
        VStack(spacing: 0) {
            Group {
                if turns.isEmpty && !planning {
                    emptyHero
                } else {
                    transcript
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .contentShape(Rectangle())
            .simultaneousGesture(TapGesture().onEnded { dismissKeyboard() })

            if turns.isEmpty && !planning {
                promptButtons
                    .opacity(promptsShown ? 1 : 0)
                    .frame(height: promptsShown ? 98 : 0, alignment: .top)
                    .clipped()
                    .allowsHitTesting(promptsShown && voicePhase == .idle)
                    .accessibilityHidden(!promptsShown || voicePhase != .idle)
                    .animation(reduceMotion ? nil : .easeOut(duration: 0.1), value: promptsShown)
            }

            composer
        }
    }

    private func finishPlan() {
        guard !planning else { return }
        withAnimation(reduceMotion ? nil : .smooth(duration: 0.28)) { mode = .chat }
        planStep = 0
        send(draft)
    }

    private var emptyHero: some View {
        VStack(spacing: 14) {
            AppLogoMark(size: 76)
            Text(asksInChinese ? zh("今天想去哪裡？") : "Where to in Hong Kong?")
                .font(.title2.weight(.heavy))
                .foregroundStyle(Theme.textPrimary)
                .multilineTextAlignment(.center)
            Text(asksInChinese ? zh("告訴我時間、心情和想去的地方，我會為你規劃路線，並考慮沿途的廁所和空調地點。") : "Tell me the time, the mood and the area. I'll plan the route, with toilets and air-con on the way.")
                .font(.subheadline)
                .foregroundStyle(Theme.textSecondary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.horizontal, 36)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
    }

    private var promptButtons: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 10) {
                ForEach(HomePrompt.allCases) { prompt in
                    promptButton(prompt)
                }
            }
            .padding(.horizontal, 12)
            .padding(.bottom, 10)
        }
        .scrollBounceBehavior(.basedOnSize)
        .geometryGroup()
    }

    private func promptButton(_ prompt: HomePrompt) -> some View {
        let busy = prompt == .nearby && locating
        let title = prompt.title(chinese: asksInChinese)
        return SuggestionCard(symbol: prompt.symbol, title: title, busy: busy) {
            use(prompt)
        }
        .disabled(planning || busy)
        .opacity(planning ? 0.45 : 1)
        .accessibilityValue(busy ? (asksInChinese ? zh("正在定位") : "Finding your location") : "")
        .accessibilityHint(prompt.hint(chinese: asksInChinese))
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
                            Text(asksInChinese ? zh("正在規劃路線…") : "Planning the route…")
                                .font(.subheadline)
                                .foregroundStyle(Theme.textSecondary)
                        }
                        .accessibilityLabel(asksInChinese ? zh("正在規劃路線") : "Planning the route")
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
            .geometryGroup()
            .simultaneousGesture(TapGesture().onEnded { dismissKeyboard() })
            .onChange(of: turns.count) { _, _ in scroll(proxy) }
            .onChange(of: planning) { _, _ in scroll(proxy) }
        }
    }

    private func turnView(_ turn: ChatMessage) -> some View {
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
                            RoundedRectangle(cornerRadius: 20, style: .continuous)
                                .fill(Theme.fill)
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
        let chinese = RouteText.usesChinese(plan, localeChinese: asksInChinese)
        return Button {
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
            onOpenPlan(plan)
        } label: {
            VStack(alignment: .leading, spacing: 0) {
                RouteSketch(points: RouteText.points(plan))
                    .frame(height: 140)
                Hairline()
                VStack(alignment: .leading, spacing: 6) {
                    Text(plan.title)
                        .font(.body.weight(.bold))
                        .foregroundStyle(Theme.textPrimary)
                        .multilineTextAlignment(.leading)
                    Text("\(RouteText.stopsCount(plan, chinese: chinese)) · \(RouteText.meta(plan, chinese: chinese))")
                        .font(.footnote)
                        .foregroundStyle(Theme.textSecondary)
                    Text(RouteText.routeLine(plan, chinese: chinese))
                        .font(.subheadline)
                        .foregroundStyle(Theme.textPrimary)
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
                    HStack(spacing: 4) {
                        Text(chinese ? zh("在地圖上查看") : "See on map")
                        Image(systemName: "arrow.right")
                    }
                    .font(.footnote.weight(.bold))
                    .foregroundStyle(Theme.brandText)
                    .padding(.top, 2)
                }
                .padding(14)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .background(Theme.surface)
            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(Theme.separator, lineWidth: 1))
        }
        .buttonStyle(SoftPress())
        .accessibilityLabel("\(plan.title). \(RouteText.routeLine(plan, chinese: chinese))")
        .accessibilityHint(chinese ? zh("在地圖上開啟這條路線") : "Opens this route on the map")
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
            if voicePhase == .idle, !brief.isEmpty {
                briefRow
            }
            composerBar
        }
        .frame(maxWidth: .infinity)
        .background(Theme.background)
        .animation(reduceMotion ? nil : .smooth(duration: 0.18), value: voicePhase)
    }

    /// Voice mode keeps the typing well's height so the dock doesn't jump.
    private static let composerHeight: CGFloat = 96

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
        .frame(minHeight: Self.composerHeight)
        .frame(height: voiceMode ? Self.composerHeight : nil)
        .clipped()
        .background(Theme.fill, in: RoundedRectangle(cornerRadius: 26, style: .continuous))
        .padding(.horizontal, 12)
        .padding(.bottom, 8)
    }

    private var typingComposer: some View {
        VStack(alignment: .leading, spacing: 8) {
            composerField
                .padding(.horizontal, 16)
                .padding(.top, 14)
                .frame(maxWidth: .infinity, alignment: .topLeading)
            HStack(spacing: 8) {
                attachMenu
                Spacer(minLength: 0)
                if canSend {
                    sendButton
                } else {
                    speakButton
                }
            }
            .padding(.horizontal, 10)
            .padding(.bottom, 10)
        }
    }

    private var voiceComposer: some View {
        ZStack {
            if voicePhase == .idle {
                Text(asksInChinese ? zh("按住說話") : "Hold to speak")
                    .font(.body.weight(.semibold))
                    .foregroundStyle(Theme.textPrimary)
                    .lineLimit(1)
                    .padding(.horizontal, 48)
                    .frame(maxWidth: .infinity, minHeight: Self.composerHeight)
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
                    .frame(maxWidth: .infinity, minHeight: Self.composerHeight)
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
                    .accessibilityLabel(voicePhase == .idle ? (asksInChinese ? zh("按住說話") : "Hold to speak") : holdHint)
                    .accessibilityValue(speech.transcript)
                    .accessibilityHint(asksInChinese ? zh("按住說話，鬆開發送，向上滑動取消") : "Hold to talk. Release to send. Swipe up to cancel.")
                    .accessibilityAddTraits(.isButton)
                    .accessibilityAction(.default) { toggleHoldForAccessibility() }
                    .accessibilityAction(named: Text(asksInChinese ? zh("取消") : "Cancel")) { cancelHold() }
                if voicePhase == .idle {
                    keyboardButton
                        .padding(.leading, 4)
                        .padding(.trailing, 10)
                }
            }
        }
        .frame(minHeight: Self.composerHeight)
    }

    private var voiceHint: Color { Color(white: 0.64) }
    private var voiceCancel: Color { Color(red: 0.98, green: 0.36, blue: 0.42) }

    private var holdHint: String {
        if voicePhase == .willCancel {
            return asksInChinese ? zh("鬆開取消") : "Release to cancel"
        }
        if voicePhase == .recording, !holdOpen {
            return asksInChinese ? zh("正在聆聽…") : "Listening…"
        }
        return asksInChinese ? zh("鬆開發送 · 上滑取消") : "Release to send · Swipe up to cancel"
    }

    private var composerField: some View {
        TextField(
            asksInChinese ? zh("問我任何問題") : "Ask anything",
            text: $draft,
            axis: .vertical
        )
        .font(.body)
        .lineLimit(1...5)
        .focused($composerFocused)
    }

    /// Pulls a place saved from social media into the request.
    private var attachMenu: some View {
        Menu {
            if savedPlaces.isEmpty {
                Text(asksInChinese ? zh("在「收藏」貼上 IG 或小紅書連結，即可在此加入地點") : "Save places from IG or RedNote in Saves to add them here")
            } else {
                Section(asksInChinese ? zh("加入收藏地點") : "Add a saved place") {
                    ForEach(savedPlaces.prefix(10), id: \.self) { name in
                        Button(name) { addPlace(name) }
                    }
                }
            }
            Button {
                use(.nearby)
            } label: {
                Label(asksInChinese ? zh("從我附近出發") : "Start near me", systemImage: "location")
            }
        } label: {
            Image(systemName: "paperclip")
                .font(.body.weight(.medium))
                .foregroundStyle(Theme.textPrimary)
                .frame(width: 36, height: 36)
                .background(Theme.background.opacity(0.6), in: Circle())
        }
        .disabled(planning)
        .accessibilityLabel(asksInChinese ? zh("加入地點") : "Add a place")
    }

    private var briefRow: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(brief.ordered) { pick in
                    Button {
                        UISelectionFeedbackGenerator().selectionChanged()
                        brief.remove(pick)
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: pick.option.symbol)
                                .font(.system(size: 12, weight: .bold))
                            Text(brief.title(of: pick, chinese: asksInChinese))
                                .font(.subheadline.weight(.semibold))
                                .lineLimit(1)
                            Image(systemName: "xmark")
                                .font(.system(size: 10, weight: .bold))
                        }
                        .foregroundStyle(Theme.brandText)
                        .padding(.horizontal, 12)
                        .frame(height: 36)
                        .background(Theme.brandSubtle, in: Capsule())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(brief.title(of: pick, chinese: asksInChinese))
                    .accessibilityHint(asksInChinese ? zh("移除") : "Removes this choice")
                }
            }
            .padding(.horizontal, 12)
            .padding(.bottom, 8)
        }
        .scrollBounceBehavior(.basedOnSize)
        .disabled(planning)
    }

    private func addPlace(_ name: String) {
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        let addition = asksInChinese ? zh("順道前往\(name)。") : "Include \(name)."
        let existing = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        draft = existing.isEmpty ? addition : "\(existing) \(addition)"
        composerFocused = true
    }

    private var speakButton: some View {
        HStack(spacing: 6) {
            Image(systemName: "waveform")
            Text(asksInChinese ? zh("說話") : "Speak")
        }
        .font(.subheadline.weight(.bold))
        .foregroundStyle(Theme.onInk)
        .padding(.horizontal, 14)
        .frame(height: 36)
        .background(Theme.ink, in: Capsule())
        .overlay(MicControl(action: enterVoiceMode))
        .opacity(planning ? 0.45 : 1)
        .allowsHitTesting(!planning)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(asksInChinese ? zh("語音輸入") : "Voice input")
        .accessibilityHint(asksInChinese ? zh("切換到按住說話") : "Switches to hold to speak")
        .accessibilityAddTraits(.isButton)
        .accessibilityAction(.default, enterVoiceMode)
    }

    private var keyboardButton: some View {
        Button(action: exitVoiceMode) {
            Image(systemName: "keyboard")
                .font(.body.weight(.medium))
                .foregroundStyle(Theme.textPrimary)
                .frame(width: 36, height: 36)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(asksInChinese ? zh("鍵盤") : "Keyboard")
        .accessibilityHint(asksInChinese ? zh("返回鍵盤輸入") : "Back to typing")
    }

    private var sendButton: some View {
        Button {
            send(draft)
        } label: {
            Image(systemName: "arrow.up")
                .font(.body.weight(.bold))
                .foregroundStyle(Theme.onInk)
                .frame(width: 36, height: 36)
                .background(Theme.ink, in: Circle())
        }
        .buttonStyle(.plain)
        .disabled(!canSend)
        .accessibilityLabel(asksInChinese ? zh("送出") : "Send")
    }

    private func showVoiceNote(_ message: String) {
        voiceNote = message
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(2.6))
            if voiceNote == message { voiceNote = nil }
        }
    }

    /// Voice recording replaces this row with the hold hint. Typing leaves the buttons in place.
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
            ? zh("請允許使用麥克風及語音辨識")
            : "Allow the microphone and speech recognition to speak a route."
        let unavailable = asksInChinese
            ? zh("目前無法使用語音辨識")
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
                try await self.speech.start(chinese: chinese, locale: speechLocale, hints: hints)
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
        let missed = asksInChinese ? zh("未偵測到說話，請再試一次") : "No speech detected, please try again"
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
        (!draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || !brief.isEmpty) && !planning
    }

    private func use(_ prompt: HomePrompt) {
        guard !planning else { return }
        if prompt == .nearby, locating { return }
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        if locating { abandonLocate() }
        if voiceMode || holdOpen { exitVoiceMode() }
        voiceNote = nil
        if prompt == .nearby {
            Task { await fillNearby() }
            return
        }
        fill(prompt, place: nil)
    }

    private func fill(_ prompt: HomePrompt, place: String?, focus: Bool = true) {
        let brief = prompt.brief(chinese: asksInChinese, place: place)
        let existing = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        if existing.isEmpty || existing == brief {
            draft = brief
        } else {
            let extra = prompt.addition(chinese: asksInChinese, place: place)
            if !existing.hasSuffix(extra) {
                draft = "\(existing) \(extra)"
            }
        }
        if focus { composerFocused = true }
    }

    private func fillNearby() async {
        locateGeneration += 1
        let generation = locateGeneration
        locating = true
        defer {
            if generation == locateGeneration { locating = false }
        }
        if catalog.isEmpty { catalog = PlaceCatalog.load() }
        let location = await locator.locate()
        guard generation == locateGeneration, !planning else { return }
        guard let location, location.horizontalAccuracy >= 0 else {
            showVoiceNote(asksInChinese ? zh("請允許定位，或輸入一個地區") : "Allow location, or type an area.")
            fill(.nearby, place: nil, focus: false)
            return
        }
        let coordinate = location.coordinate
        guard HongKong.contains(latitude: coordinate.latitude, longitude: coordinate.longitude) else {
            showVoiceNote(asksInChinese ? zh("此位置不在香港，請輸入一個地區") : "That spot isn't in Hong Kong. Type an area.")
            fill(.nearby, place: nil, focus: false)
            return
        }
        // A fuzzy fix would name the wrong block, so leave the area for the user to type.
        guard location.horizontalAccuracy <= 1_500 else {
            showVoiceNote(asksInChinese ? zh("定位不夠準確，你可以輸入地區") : "That location is too rough. You can type an area.")
            fill(.nearby, place: nil, focus: false)
            return
        }
        guard let place = nearestPlace(to: location) else {
            showVoiceNote(asksInChinese ? zh("附近沒有已知的地點，你可以輸入地區") : "No familiar place is nearby. You can type an area.")
            fill(.nearby, place: nil, focus: false)
            return
        }
        fill(.nearby, place: asksInChinese ? zh(place.nameZh) : place.nameEn)
    }

    private func nearestPlace(to location: CLLocation) -> CatalogPlace? {
        let rounded = HongKong.rounded(
            latitude: location.coordinate.latitude,
            longitude: location.coordinate.longitude
        )
        let best = catalog.min { lhs, rhs in
            GeoMath.distanceMeters(
                fromLat: rounded.latitude,
                fromLon: rounded.longitude,
                toLat: lhs.latitude,
                toLon: lhs.longitude
            ) < GeoMath.distanceMeters(
                fromLat: rounded.latitude,
                fromLon: rounded.longitude,
                toLat: rhs.latitude,
                toLon: rhs.longitude
            )
        }
        guard let best else { return nil }
        let meters = GeoMath.distanceMeters(
            fromLat: rounded.latitude,
            fromLon: rounded.longitude,
            toLat: best.latitude,
            toLon: best.longitude
        )
        return meters <= 5_000 ? best : nil
    }

    /// Names the catalog place nearest the phone, so "Near me" reaches the planner as an area.
    private func locateForBrief() async {
        locateGeneration += 1
        let generation = locateGeneration
        if catalog.isEmpty { catalog = PlaceCatalog.load() }
        let location = await locator.locate()
        guard generation == locateGeneration, brief.wantsNearby,
              let location, location.horizontalAccuracy >= 0, location.horizontalAccuracy <= 1_500,
              HongKong.contains(latitude: location.coordinate.latitude, longitude: location.coordinate.longitude),
              let place = nearestPlace(to: location) else { return }
        brief.nearPlace = asksInChinese ? zh(place.nameZh) : place.nameEn
    }

    private func abandonLocate() {
        locateGeneration += 1
        locating = false
        locator.cancel()
    }

    private func applySeed(resetActivity: Bool) {
        conversationID = seed.id
        turns = seed.messages
        planning = false
        if !seed.messages.isEmpty { mode = .chat }
        guard resetActivity else { return }
        draft = ""
        brief = PlanBrief()
        planStep = 0
        composerFocused = false
        discardVoice()
        abandonLocate()
        applyPrompt()
    }

    /// A new chat and its prompt can arrive in the same update, so the reset above must not wipe the prompt.
    private func applyPrompt() {
        guard let prompt, !planning else { return }
        mode = .chat
        if voiceMode || holdOpen { exitVoiceMode() }
        draft = prompt.text
        composerFocused = true
        onPromptConsumed()
    }

    /// A reply can land after this screen was rebuilt. Keep it when it continues the open chat.
    private func adoptReply(_ incoming: ChatSeed) {
        guard incoming.id == conversationID, incoming.messages.count > turns.count else { return }
        let known = incoming.messages.prefix(turns.count)
        guard known.map(\.id) == turns.map(\.id) else { return }
        turns = incoming.messages
        planning = false
    }

    private func send(_ raw: String) {
        let typed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        let text = [typed, brief.text(chinese: asksInChinese)]
            .filter { !$0.isEmpty }
            .joined(separator: "\n\n")
        guard !text.isEmpty, !planning else { return }
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        voiceNote = nil
        draft = ""
        brief = PlanBrief()
        composerFocused = false
        let chatID = conversationID
        turns.append(ChatMessage(id: UUID(), role: .user, text: text))
        commit(chatID, turns)
        planning = true
        let history = Self.apiHistory(turns)
        if catalog.isEmpty { catalog = PlaceCatalog.load() }
        let places = catalog
        let configuration = AppConfiguration.load()
        let chinese = asksInChinese || RouteText.containsChinese(text)
        let snapshot = turns
        Task {
            let reply = await DeepSeekPlanner(
                apiKey: configuration.deepSeekAPIKey,
                model: configuration.deepSeekModel
            ).reply(history: history, catalog: places, chinese: chinese)
            var text = reply.text
            var plan = reply.plan
            if let drafted = plan {
                let ruled = await TravelRule.apply(to: drafted, from: Self.lastKnownOrigin(), chinese: chinese)
                plan = ruled.plan
                text += "\n\n" + ruled.note
            }
            let updated = snapshot + [ChatMessage(id: UUID(), role: .assistant, text: text, plan: plan)]
            if chatID == conversationID, turns.map(\.id) == snapshot.map(\.id) {
                turns = updated
                planning = false
            }
            commit(chatID, updated)
        }
    }

    private func commit(_ id: UUID, _ messages: [ChatMessage]) {
        guard let title = ChatRecord.title(from: messages) else { return }
        onConversationChange(
            ChatRecord(
                id: id,
                title: title,
                messages: messages,
                pinned: false,
                updatedAt: Date(),
                createdAt: Date()
            )
        )
    }

    private func scroll(_ proxy: ScrollViewProxy) {
        if reduceMotion {
            proxy.scrollTo("bottom", anchor: .bottom)
        } else {
            withAnimation { proxy.scrollTo("bottom", anchor: .bottom) }
        }
    }

    /// The phone's last fix, without asking for a new one, when it is in Hong Kong.
    private static func lastKnownOrigin() -> CLLocationCoordinate2D? {
        let manager = CLLocationManager()
        guard [.authorizedWhenInUse, .authorizedAlways].contains(manager.authorizationStatus),
              let location = manager.location,
              location.horizontalAccuracy >= 0, location.horizontalAccuracy <= 1_500,
              Date().timeIntervalSince(location.timestamp) < 30 * 60,
              HongKong.contains(latitude: location.coordinate.latitude, longitude: location.coordinate.longitude) else { return nil }
        return location.coordinate
    }

    private static func apiHistory(_ turns: [ChatMessage]) -> [(role: String, text: String)] {
        turns.suffix(8).map { turn in
            var text = turn.text
            if let plan = turn.plan {
                text += "\nstops: " + plan.stops.map(\.id).joined(separator: ", ")
            }
            return (turn.role == .user ? "user" : "assistant", text)
        }
    }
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

private enum HomePrompt: CaseIterable, Identifiable {
    case nearby
    case food
    case photo
    case easy
    case rainy
    case cool

    var id: Self { self }

    var symbol: String {
        switch self {
        case .nearby: "location.fill"
        case .food: "fork.knife"
        case .photo: "camera.fill"
        case .easy: "figure.walk"
        case .rainy: "cloud.rain"
        case .cool: "snowflake"
        }
    }

    func title(chinese: Bool) -> String {
        switch self {
        case .nearby: chinese ? zh("從附近出發") : "Start near me"
        case .food: chinese ? zh("美食路線") : "Food walk"
        case .photo: chinese ? zh("攝影路線") : "Photo spots"
        case .easy: chinese ? zh("輕鬆行") : "Easy walk"
        case .rainy: chinese ? zh("雨天") : "Rainy day"
        case .cool: chinese ? zh("涼快又有座位") : "Cool & seated"
        }
    }

    func hint(chinese: Bool) -> String {
        switch self {
        case .nearby:
            chinese ? zh("根據你的位置，填入一條從附近出發的路線") : "Fills a walk starting near you"
        case .food:
            chinese ? zh("填入一條沿途品嘗美食的路線") : "Fills a walk with food along the way"
        case .photo:
            chinese ? zh("填入一條拍照及欣賞風景的路線") : "Fills a walk for photos and views"
        case .easy:
            chinese ? zh("填入一條約兩小時、少走樓梯的路線") : "Fills an easy walk of about two hours"
        case .rainy:
            chinese ? zh("填入一條經室內及有蓋通道、不會淋濕的路線") : "Fills a route that stays indoors or under cover"
        case .cool:
            chinese ? zh("填入一條沿途有空調、座位及廁所的路線") : "Fills a route with air-con, seats and toilets on the way"
        }
    }

    func brief(chinese: Bool, place: String?) -> String {
        switch self {
        case .nearby:
            if let place, !place.isEmpty {
                return chinese
                    ? zh("我在\(place)附近，想從這裡出發，以步行為主。")
                    : "I'm near \(place). Plan a walk from here, mostly on foot."
            }
            return chinese
                ? zh("我想從附近出發，以步行為主。")
                : "Plan a walk starting nearby, mostly on foot."
        case .food:
            return chinese
                ? zh("我想走一條美食路線，途經街市或小食店，邊走邊吃。")
                : "Plan a food walk with markets or snacks along the way."
        case .photo:
            return chinese
                ? zh("我想走一條攝影路線，優先安排風景優美、適合拍照的地點。")
                : "Plan a photo walk, with views and good places to take pictures."
        case .easy:
            return chinese
                ? zh("我想輕鬆步行約兩小時，節奏較慢，少走樓梯。")
                : "Plan an easy walk of about two hours, slow pace, few stairs."
        case .rainy:
            return chinese
                ? zh("今天下雨，我想走一條室內或有蓋的路線，可經過商場及天橋。")
                : "It's raining. Plan a route that stays indoors or under cover, through malls and footbridges."
        case .cool:
            return chinese
                ? zh("我想走一條輕鬆的路線，沿途有空調地點、座位及廁所。")
                : "Plan an easy route with air-conditioned stops, places to sit and toilets along the way."
        }
    }

    func addition(chinese: Bool, place: String?) -> String {
        switch self {
        case .nearby:
            if let place, !place.isEmpty {
                return chinese ? zh("從\(place)附近出發") : "starting near \(place)"
            }
            return chinese ? zh("從附近出發") : "starting nearby"
        case .food:
            return chinese ? zh("沿途品嘗美食") : "with food along the way"
        case .photo:
            return chinese ? zh("順道拍照及欣賞風景") : "with photo stops and views"
        case .easy:
            return chinese ? zh("約兩小時，步調輕鬆，少走樓梯") : "about two easy hours with few stairs"
        case .rainy:
            return chinese ? zh("盡量經室內及有蓋通道") : "staying indoors or under cover"
        case .cool:
            return chinese ? zh("沿途有空調、座位及廁所") : "with air-con, seats and toilets on the way"
        }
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
    PlannerScreen(onOpenPlan: { _ in })
}
