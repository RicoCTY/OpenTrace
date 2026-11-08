import CoreLocation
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
    var loadToken: Int = 0
    var seed: ChatSeed = ChatSeed(id: UUID(), messages: [])
    var onOpenPlan: (Itinerary) -> Void
    var onConversationChange: (ChatRecord) -> Void = { _ in }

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
    @Environment(\.scenePhase) private var scenePhase

    private var asksInChinese: Bool {
        locale.language.languageCode == .chinese
    }

    var body: some View {
        ZStack {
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
                        .frame(height: promptsShown ? 48 : 0, alignment: .top)
                        .clipped()
                        .allowsHitTesting(promptsShown && voicePhase == .idle)
                        .accessibilityHidden(!promptsShown || voicePhase != .idle)
                        .animation(reduceMotion ? nil : .easeOut(duration: 0.1), value: promptsShown)
                }

                composer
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
        }
        .onChange(of: loadToken, initial: true) { previous, token in
            applySeed(resetActivity: previous != token)
        }
        .onChange(of: seed) { _, incoming in
            adoptReply(incoming)
        }
        .onChange(of: scenePhase) { _, phase in
            if phase != .active { cancelHold() }
        }
        .onDisappear {
            cancelHold()
            abandonLocate()
        }
    }

    private var emptyHero: some View {
        VStack(spacing: 18) {
            Image("AppLogo", bundle: .main)
                .resizable()
                .scaledToFit()
                .frame(width: 88, height: 88)
                .accessibilityHidden(true)
            Text(asksInChinese ? "今日想去邊？" : "Where do you want to go?")
                .font(.title2.bold())
                .foregroundStyle(Theme.textPrimary)
                .multilineTextAlignment(.center)
        }
        .padding(.horizontal, 32)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
    }

    private var promptButtons: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(HomePrompt.allCases) { prompt in
                    promptButton(prompt)
                }
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 12)
        }
        .scrollBounceBehavior(.basedOnSize)
        .geometryGroup()
    }

    private func promptButton(_ prompt: HomePrompt) -> some View {
        let accent = prompt.accent
        let busy = prompt == .nearby && locating
        let title = prompt.title(chinese: asksInChinese)
        return Button {
            use(prompt)
        } label: {
            HStack(spacing: 6) {
                ZStack {
                    Image(systemName: prompt.symbol)
                        .font(.system(size: 15, weight: .semibold))
                        .opacity(busy ? 0 : 1)
                    if busy {
                        ProgressView()
                            .controlSize(.small)
                            .tint(Theme.brand)
                    }
                }
                .frame(width: 16, height: 16)
                Text(title)
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(1)
            }
            .foregroundStyle(accent ? Theme.brand : Theme.textPrimary)
            .padding(.horizontal, 14)
            .frame(height: 36)
            .background(accent ? Theme.brandSubtle : Theme.surface, in: Capsule())
        }
        .buttonStyle(SoftPress())
        .disabled(planning || busy)
        .opacity(planning ? 0.45 : 1)
        .accessibilityLabel(title)
        .accessibilityValue(busy ? (asksInChinese ? "正在定位" : "Finding your location") : "")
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
            showVoiceNote(asksInChinese ? "請允許定位，或者打一個地區" : "Allow location, or type an area.")
            fill(.nearby, place: nil, focus: false)
            return
        }
        let coordinate = location.coordinate
        guard HongKong.contains(latitude: coordinate.latitude, longitude: coordinate.longitude) else {
            showVoiceNote(asksInChinese ? "呢個位置唔喺香港，請打一個地區" : "That spot isn't in Hong Kong. Type an area.")
            fill(.nearby, place: nil, focus: false)
            return
        }
        // A fuzzy fix would name the wrong block, so leave the area for the user to type.
        guard location.horizontalAccuracy <= 1_500 else {
            showVoiceNote(asksInChinese ? "定位唔夠準，你可以打地區" : "That location is too rough. You can type an area.")
            fill(.nearby, place: nil, focus: false)
            return
        }
        guard let place = nearestPlace(to: location) else {
            showVoiceNote(asksInChinese ? "附近未有熟悉的地方，你可以打地區" : "No familiar place is nearby. You can type an area.")
            fill(.nearby, place: nil, focus: false)
            return
        }
        fill(.nearby, place: asksInChinese ? place.nameZh : place.nameEn)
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

    private func abandonLocate() {
        locateGeneration += 1
        locating = false
        locator.cancel()
    }

    private func applySeed(resetActivity: Bool) {
        conversationID = seed.id
        turns = seed.messages
        planning = false
        guard resetActivity else { return }
        draft = ""
        composerFocused = false
        discardVoice()
        abandonLocate()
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
        let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, !planning else { return }
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        voiceNote = nil
        draft = ""
        composerFocused = false
        let chatID = conversationID
        turns.append(ChatMessage(id: UUID(), role: .user, text: text))
        commit(chatID, turns)
        planning = true
        let history = Self.apiHistory(turns)
        if catalog.isEmpty { catalog = PlaceCatalog.load() }
        let places = catalog
        let configuration = AppConfiguration.load()
        let chinese = asksInChinese || Self.containsChinese(text)
        let snapshot = turns
        Task {
            let reply = await DeepSeekPlanner(
                apiKey: configuration.deepSeekAPIKey,
                model: configuration.deepSeekModel
            ).reply(history: history, catalog: places, chinese: chinese)
            let updated = snapshot + [ChatMessage(id: UUID(), role: .assistant, text: reply.text, plan: reply.plan)]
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

    private static func apiHistory(_ turns: [ChatMessage]) -> [(role: String, text: String)] {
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

    var id: Self { self }
    var accent: Bool { self == .nearby }

    var symbol: String {
        switch self {
        case .nearby: "location.fill"
        case .food: "fork.knife"
        case .photo: "camera.fill"
        case .easy: "figure.walk"
        }
    }

    func title(chinese: Bool) -> String {
        switch self {
        case .nearby: chinese ? "附近行" : "Nearby"
        case .food: chinese ? "搵食" : "Food"
        case .photo: chinese ? "影相" : "Photos"
        case .easy: chinese ? "輕鬆行" : "Easy walk"
        }
    }

    func hint(chinese: Bool) -> String {
        switch self {
        case .nearby:
            chinese ? "用你嘅位置填一條由附近起步的路線" : "Fills a walk starting near you"
        case .food:
            chinese ? "填一條沿路食嘢的路線" : "Fills a walk with food along the way"
        case .photo:
            chinese ? "填一條影相同睇風景的路線" : "Fills a walk for photos and views"
        case .easy:
            chinese ? "填一條約兩小時、少上台階的路線" : "Fills an easy walk of about two hours"
        }
    }

    func brief(chinese: Bool, place: String?) -> String {
        switch self {
        case .nearby:
            if let place, !place.isEmpty {
                return chinese
                    ? "我喺\(place)附近，想由呢度行出去，以步行為主。"
                    : "I'm near \(place). Plan a walk from here, mostly on foot."
            }
            return chinese
                ? "我想由附近起步，以步行為主。"
                : "Plan a walk starting nearby, mostly on foot."
        case .food:
            return chinese
                ? "想行一條美食路線，經過街市或者小食，行一段食一段。"
                : "Plan a food walk with markets or snacks along the way."
        case .photo:
            return chinese
                ? "想行影相路線，優先風景同適合影相的地方。"
                : "Plan a photo walk, with views and good places to take pictures."
        case .easy:
            return chinese
                ? "想輕鬆行大約兩小時，節奏慢，少上台階。"
                : "Plan an easy walk of about two hours, slow pace, few stairs."
        }
    }

    func addition(chinese: Bool, place: String?) -> String {
        switch self {
        case .nearby:
            if let place, !place.isEmpty {
                return chinese ? "由\(place)附近起步" : "starting near \(place)"
            }
            return chinese ? "由附近起步" : "starting nearby"
        case .food:
            return chinese ? "沿路搵食" : "with food along the way"
        case .photo:
            return chinese ? "順路影相同睇風景" : "with photo stops and views"
        case .easy:
            return chinese ? "大約兩小時，行得輕鬆，少上台階" : "about two easy hours with few stairs"
        }
    }
}

@MainActor
private final class OneShotLocation: NSObject, CLLocationManagerDelegate {
    private let manager = CLLocationManager()
    private var continuation: CheckedContinuation<CLLocation?, Never>?
    private var waitingForAuth = false

    func locate() async -> CLLocation? {
        if continuation != nil { finish(nil) }
        let status = manager.authorizationStatus
        if status == .denied || status == .restricted { return nil }
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyHundredMeters
        return await withCheckedContinuation { continuation in
            self.continuation = continuation
            if status == .notDetermined {
                waitingForAuth = true
                manager.requestWhenInUseAuthorization()
            } else {
                waitingForAuth = false
                manager.requestLocation()
            }
        }
    }

    func cancel() {
        waitingForAuth = false
        manager.stopUpdatingLocation()
        finish(nil)
    }

    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        let status = manager.authorizationStatus
        Task { @MainActor in
            guard self.waitingForAuth, self.continuation != nil else { return }
            switch status {
            case .authorizedWhenInUse, .authorizedAlways:
                self.waitingForAuth = false
                self.manager.requestLocation()
            case .denied, .restricted:
                self.waitingForAuth = false
                self.finish(nil)
            default:
                break
            }
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        let location = locations.last
        Task { @MainActor in
            self.finish(location)
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        _ = error
        Task { @MainActor in
            self.finish(nil)
        }
    }

    private func finish(_ location: CLLocation?) {
        waitingForAuth = false
        continuation?.resume(returning: location)
        continuation = nil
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
