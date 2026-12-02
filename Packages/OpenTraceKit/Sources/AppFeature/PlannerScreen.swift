import CoreLocation
import SwiftUI
import UIKit
import WTCore
import WTDesignSystem
import WTMap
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
    var onOpenPlan: (Itinerary) -> Void
    var onConversationChange: (ChatRecord) -> Void = { _ in }
    var onOpenMenu: () -> Void = {}
    var onShowHistory: () -> Void = {}
    var onNewChat: () -> Void = {}
    var onPromptConsumed: () -> Void = {}
    @Bindable var session: PlanSession
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.locale) private var locale
    @State private var draft = ""
    @State private var conversationID = UUID()
    @State private var turns: [ChatMessage] = []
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

    private var brief: PlanBrief {
        get { session.brief }
        nonmutating set { session.brief = newValue }
    }
    private var mode: PlannerMode {
        get { session.mode }
        nonmutating set { session.mode = newValue }
    }
    private var offers: [Itinerary] {
        get { session.offers }
        nonmutating set { session.offers = newValue }
    }
    private var offerPage: Int {
        get { session.offerPage }
        nonmutating set { session.offerPage = newValue }
    }
    private var offering: Bool {
        get { session.offering }
        nonmutating set { session.offering = newValue }
    }
    private var offerNote: String? {
        get { session.offerNote }
        nonmutating set { session.offerNote = newValue }
    }
    /// The open chat is still waiting for its reply.
    private var planning: Bool { session.pendingChat == conversationID }

    private var asksInChinese: Bool {
        locale.language.languageCode == .chinese
    }

    var body: some View {
        ZStack {
            if mode == .plan {
                planBody
                    .transition(.opacity)
            } else {
                chatBody
                    .transition(.opacity)
            }
        }
        .modifier(EdgeBar(edge: .top) { header })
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
        .background(Theme.surface.ignoresSafeArea())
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
            GlassCircleButton(symbol: "line.3.horizontal", label: asksInChinese ? zh("對話紀錄") : "Chat history", action: onShowHistory)
        } center: {
            PlannerModeSwitch(mode: $session.mode, chinese: asksInChinese)
        } trailing: {
            GlassCircleButton(symbol: "square.and.pencil", label: asksInChinese ? zh("新對話") : "New chat", action: startNewChat)
        }
        .padding(.horizontal, 6)
    }

    private var chatBody: some View {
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
        .modifier(EdgeBar(edge: .bottom) {
            VStack(spacing: 0) {
                if turns.isEmpty && !planning {
                    promptButtons
                        .opacity(promptsShown ? 1 : 0)
                        .frame(height: promptsShown ? 64 : 0, alignment: .top)
                        .clipped()
                        .allowsHitTesting(promptsShown && voicePhase == .idle)
                        .accessibilityHidden(!promptsShown || voicePhase != .idle)
                        .animation(reduceMotion ? nil : .easeOut(duration: 0.1), value: promptsShown)
                }
                composer
            }
        })
    }

    /// Plan mode: the question pages, then three routes to choose from.
    @ViewBuilder
    private var planBody: some View {
        if offering || !offers.isEmpty || offerNote != nil {
            offerDeck
        } else {
            VStack(spacing: 0) {
                Spacer(minLength: 16)
                GuideCard(
                    brief: $session.brief,
                    chinese: asksInChinese,
                    planning: offering,
                    onFinish: finishPlan,
                    onClose: closeGuide
                )
                .padding(.horizontal, 20)
                .padding(.bottom, 16)
            }
        }
    }

    private func closeGuide() {
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        brief = PlanBrief()
        withAnimation(reduceMotion ? nil : .smooth(duration: 0.28)) { mode = .chat }
    }

    /// Clears the routes on offer and shows the questions again, with the earlier answers still picked.
    private func restartPlan() {
        guard !offering else { return }
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        offers = []
        offerNote = nil
    }

    private func finishPlan() {
        guard !offering else { return }
        requestOffers()
    }

    private func requestOffers() {
        let text = brief.text(chinese: asksInChinese)
        guard !text.isEmpty else { return }
        let modes = TravelRule.Modes(brief: brief)
        offers = []
        offerPage = 0
        offerNote = nil
        offering = true
        if catalog.isEmpty { catalog = PlaceCatalog.load() }
        let places = catalog
        let configuration = AppConfiguration.load()
        let chinese = asksInChinese || RouteText.containsChinese(text)
        let summary = brief.reviewRows(chinese: asksInChinese).map(\.value).joined(separator: " · ")
        let session = session
        let record = onConversationChange
        Task {
            let drafted = await DeepSeekPlanner(
                apiKey: configuration.deepSeekAPIKey,
                model: configuration.deepSeekModel
            ).plans(brief: text, catalog: places, chinese: chinese)
            var ruled: [Itinerary] = []
            for plan in drafted {
                let result = await TravelRule.apply(to: plan, from: Self.lastKnownOrigin(), chinese: chinese, modes: modes)
                ruled.append(result.plan)
            }
            session.offers = ruled
            session.offering = false
            if ruled.isEmpty {
                session.offerNote = chinese
                    ? zh("暫時未能規劃路線，請再試一次。")
                    : "Couldn't plan routes just now. Try again."
                return
            }
            let messages = [ChatMessage(id: UUID(), role: .user, text: summary.isEmpty ? text : summary)]
                + ruled.enumerated().map { index, plan in
                    let heading = chinese ? zh("路線 \(index + 1)") : "Route \(index + 1)"
                    let body = plan.localizedSummary(chinese: chinese).isEmpty
                        ? plan.localizedTitle(chinese: chinese)
                        : plan.localizedSummary(chinese: chinese)
                    return ChatMessage(id: UUID(), role: .assistant, text: "\(heading): \(body)", plan: plan)
                }
            if let title = ChatRecord.title(from: messages) {
                record(ChatRecord(id: UUID(), title: title, messages: messages, pinned: false, updatedAt: Date(), createdAt: Date()))
            }
        }
    }

    private var emptyHero: some View {
        AppLogoMark(size: 88, monochrome: true, tint: Theme.textSecondary.opacity(0.45))
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
    }

    private var offerDeck: some View {
        VStack(spacing: 16) {
            if offering {
                ProgressView()
                Text(asksInChinese ? zh("正在規劃幾條路線…") : "Planning a few routes…")
                    .font(.subheadline)
                    .foregroundStyle(Theme.textSecondary)
            } else if offers.isEmpty {
                EmptyState(
                    asksInChinese ? zh("未能規劃路線") : "Couldn't plan routes",
                    message: offerNote ?? "",
                    symbol: "exclamationmark.triangle",
                    actionTitle: asksInChinese ? zh("再試一次") : "Try again",
                    action: requestOffers
                )
            } else {
                HStack {
                    Text(asksInChinese ? zh("選一條路線") : "Choose a route")
                        .font(.title3.weight(.heavy))
                        .foregroundStyle(Theme.textPrimary)
                    Spacer(minLength: 8)
                    Button(asksInChinese ? zh("重新回答") : "Start again", action: restartPlan)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Theme.brandText)
                        .frame(minHeight: 44)
                }
                .padding(.horizontal, 20)
                if offers.count > 1 {
                    Text(asksInChinese
                        ? zh("第 \(offerPage + 1) 條，共 \(offers.count) 條 · 左右滑動比較")
                        : "Route \(offerPage + 1) of \(offers.count) · Swipe to compare")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(Theme.textSecondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 20)
                        .padding(.top, -8)
                }
                TabView(selection: $session.offerPage) {
                    ForEach(Array(offers.enumerated()), id: \.element.id) { index, plan in
                        offerCard(plan)
                            .padding(.horizontal, 20)
                            .padding(.bottom, 8)
                            .tag(index)
                    }
                }
                .tabViewStyle(.page(indexDisplayMode: .never))
                .frame(maxHeight: 500)
                if offers.count > 1 {
                    HStack(spacing: 6) {
                        ForEach(offers.indices, id: \.self) { index in
                            Capsule()
                                .fill(index == offerPage ? Theme.brand : Theme.stroke)
                                .frame(width: index == offerPage ? 20 : 8, height: 8)
                        }
                    }
                    .animation(reduceMotion ? nil : .smooth(duration: 0.2), value: offerPage)
                    .accessibilityHidden(true)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func offerCard(_ plan: Itinerary) -> some View {
        let chinese = RouteText.usesChinese(plan, localeChinese: asksInChinese)
        return VStack(alignment: .leading, spacing: 0) {
            Group {
                if plan.stops.isEmpty {
                    Theme.fill
                } else {
                    RouteMapImage(id: plan.id.uuidString, points: RouteText.points(plan), modes: plan.legs.map(\.mode))
                }
            }
            .frame(height: 180)
            .frame(maxWidth: .infinity)
            .clipped()
            VStack(alignment: .leading, spacing: 8) {
                Text(RouteText.duration(plan.durationMin, chinese: chinese))
                    .font(.footnote.weight(.bold))
                    .foregroundStyle(Theme.brandText)
                Text(plan.localizedTitle(chinese: chinese))
                    .font(.title3.weight(.heavy))
                    .foregroundStyle(Theme.textPrimary)
                    .fixedSize(horizontal: false, vertical: true)
                let summary = plan.localizedSummary(chinese: chinese)
                if !summary.isEmpty {
                    Text(summary)
                        .font(.subheadline)
                        .foregroundStyle(Theme.textSecondary)
                        .lineLimit(4)
                        .fixedSize(horizontal: false, vertical: true)
                }
                InkButton(chinese ? zh("選擇這個計劃") : "Choose this plan") {
                    UIImpactFeedbackGenerator(style: .light).impactOccurred()
                    offers = []
                    offerNote = nil
                    onOpenPlan(plan)
                }
                .padding(.top, 4)
            }
            .padding(16)
        }
        .background(Theme.surface)
        .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).strokeBorder(Theme.separator, lineWidth: 1))
    }

    private var promptButtons: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            promptRow
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
        }
        .scrollBounceBehavior(.basedOnSize)
        .geometryGroup()
    }

    @ViewBuilder
    private var promptRow: some View {
        let pills = HStack(spacing: 10) {
            ForEach(HomePrompt.allCases) { prompt in
                promptButton(prompt)
            }
        }
        if #available(iOS 26, *) {
            GlassEffectContainer(spacing: 10) { pills }
        } else {
            pills
        }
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
                    if !planning, let last = turns.last, last.role == .assistant {
                        if let questions = last.questions, !questions.isEmpty {
                            ChatQuestionCard(
                                questions: questions,
                                chinese: asksInChinese
                            ) { answer in
                                send(answer)
                            }
                            .id("questions-\(last.id.uuidString)")
                            .transition(.opacity)
                        }
                        if let suggestions = last.suggestions, !suggestions.isEmpty {
                            suggestedReplies(suggestions)
                                .transition(.opacity)
                        }
                    }
                    if planning {
                        HStack(spacing: 6) {
                            Image(systemName: "ellipsis")
                                .symbolEffect(.variableColor.iterative, isActive: !reduceMotion)
                            Text(asksInChinese ? zh("思考中…") : "Thinking…")
                        }
                        .font(.subheadline)
                        .foregroundStyle(Theme.textSecondary)
                        .accessibilityElement(children: .combine)
                        .accessibilityLabel(asksInChinese ? zh("思考中") : "Thinking")
                    }
                    Color.clear.frame(height: 1).id("bottom")
                }
                .padding(.horizontal, 20)
                .padding(.top, 8)
                .padding(.bottom, 12)
            }
            .scrollDismissesKeyboard(.interactively)
            .scrollContentBackground(.hidden)
            .background(Theme.surface)
            .geometryGroup()
            .simultaneousGesture(TapGesture().onEnded { dismissKeyboard() })
            .onChange(of: turns.count) { _, _ in scroll(proxy) }
            .onChange(of: planning) { _, _ in scroll(proxy) }
            .animation(reduceMotion ? nil : .easeOut(duration: 0.2), value: turns.last?.id)
        }
    }

    private func turnView(_ turn: ChatMessage) -> some View {
        VStack(alignment: turn.role == .user ? .trailing : .leading, spacing: 10) {
            HStack {
                if turn.role == .user { Spacer(minLength: 48) }
                Text(turn.role == .assistant ? Self.formatted(turn.text) : AttributedString(turn.text))
                    .font(.body)
                    .foregroundStyle(Theme.textPrimary)
                    .lineSpacing(3)
                    .multilineTextAlignment(.leading)
                    .padding(.horizontal, turn.role == .user ? 14 : 0)
                    .padding(.vertical, turn.role == .user ? 10 : 0)
                    .background {
                        if turn.role == .user {
                            RoundedRectangle(cornerRadius: 22, style: .continuous)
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

    /// Follow-ups the AI offered under its latest reply. A tap sends one as the user's message.
    private func suggestedReplies(_ suggestions: [String]) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(suggestions, id: \.self) { suggestion in
                Button {
                    send(suggestion)
                } label: {
                    HStack(spacing: 8) {
                        Text(suggestion)
                            .font(.subheadline.weight(.medium))
                            .multilineTextAlignment(.leading)
                        Image(systemName: "arrow.up.right")
                            .font(.caption.weight(.bold))
                            .foregroundStyle(Theme.textSecondary)
                    }
                    .foregroundStyle(Theme.textPrimary)
                    .padding(.horizontal, 14)
                    .frame(minHeight: 38)
                    .modifier(PillGlass())
                }
                .buttonStyle(.plain)
                .accessibilityHint(asksInChinese ? zh("傳送這個回覆") : "Sends this reply")
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func planCard(_ plan: Itinerary) -> some View {
        let chinese = RouteText.usesChinese(plan, localeChinese: asksInChinese)
        return Button {
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
            onOpenPlan(plan)
        } label: {
            VStack(alignment: .leading, spacing: 0) {
                RouteMapImage(id: plan.id.uuidString, points: RouteText.points(plan), modes: plan.legs.map(\.mode))
                    .frame(height: 170)
                Hairline()
                VStack(alignment: .leading, spacing: 6) {
                    Text(plan.localizedTitle(chinese: chinese))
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
        .accessibilityLabel("\(plan.localizedTitle(chinese: chinese)). \(RouteText.routeLine(plan, chinese: chinese))")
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
            composerBar
        }
        .frame(maxWidth: .infinity)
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
        .modifier(ComposerGlass())
        .padding(.horizontal, 16)
        .padding(.bottom, 8)
    }

    private var typingComposer: some View {
        VStack(alignment: .leading, spacing: 8) {
            composerField
                .padding(.horizontal, 16)
                .padding(.top, 14)
                .frame(maxWidth: .infinity, alignment: .topLeading)
            HStack(spacing: 8) {
                Spacer(minLength: 0)
                if planning {
                    stopButton
                } else if canSend {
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
            asksInChinese ? zh("問我任何問題") : "Ask Anything",
            text: $draft,
            axis: .vertical
        )
        .font(.body)
        .lineLimit(1...5)
        .focused($composerFocused)
    }

    private var speakButton: some View {
        Image(systemName: "mic.fill")
            .font(.body.weight(.semibold))
            .foregroundStyle(Theme.onBrand)
            .frame(width: 36, height: 36)
            .background(Theme.brand, in: Circle())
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

    private var stopButton: some View {
        Button(action: stopReply) {
            Image(systemName: "stop.fill")
                .font(.system(size: 13, weight: .bold))
                .foregroundStyle(Theme.onBrand)
                .frame(width: 36, height: 36)
                .background(Theme.brand, in: Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(asksInChinese ? zh("停止回覆") : "Stop reply")
    }

    private var sendButton: some View {
        Button {
            send(draft)
        } label: {
            Image(systemName: "arrow.up")
                .font(.body.weight(.bold))
                .foregroundStyle(Theme.onBrand)
                .frame(width: 36, height: 36)
                .background(Theme.brand, in: Circle())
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
        let transaction = Transaction(animation: reduceMotion ? nil : .easeOut(duration: 0.1))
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
        guard resetActivity else { return }
        if !seed.messages.isEmpty { mode = .chat }
        draft = ""
        // Routes still being made finish and stay on offer.
        if !offering {
            brief = PlanBrief()
            offers = []
            offerNote = nil
        }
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
        if session.pendingChat == incoming.id { session.pendingChat = nil }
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
        session.pendingChat = chatID
        let session = session
        let history = Self.apiHistory(turns)
        if catalog.isEmpty { catalog = PlaceCatalog.load() }
        let places = catalog
        let configuration = AppConfiguration.load()
        let chinese = asksInChinese || RouteText.containsChinese(text)
        let snapshot = turns
        session.chatTask = Task {
            let reply = await DeepSeekPlanner(
                apiKey: configuration.deepSeekAPIKey,
                model: configuration.deepSeekModel
            ).reply(history: history, catalog: places, chinese: chinese)
            guard !Task.isCancelled else { return }
            var text = reply.text
            var plan = reply.plan
            if let drafted = plan {
                let ruled = await TravelRule.apply(to: drafted, from: Self.lastKnownOrigin(), chinese: chinese)
                plan = ruled.plan
                text += "\n\n" + ruled.note
            }
            let questions = reply.questions.isEmpty ? nil : reply.questions
            let suggestions = reply.suggestions.isEmpty ? nil : reply.suggestions
            let updated = snapshot + [ChatMessage(id: UUID(), role: .assistant, text: text, plan: plan, questions: questions, suggestions: suggestions)]
            if chatID == conversationID, turns.map(\.id) == snapshot.map(\.id) {
                turns = updated
            }
            commit(chatID, updated)
            if session.pendingChat == chatID {
                session.pendingChat = nil
                session.chatTask = nil
            }
        }
    }

    /// Stops the reply being written. The question stays in the chat, as in other chat apps.
    private func stopReply() {
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        session.chatTask?.cancel()
        session.chatTask = nil
        session.pendingChat = nil
    }

    /// Opens an empty chat at once, in Chat mode, even while the old one is mid-reply or showing routes.
    private func startNewChat() {
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        if voiceMode || holdOpen { exitVoiceMode() }
        composerFocused = false
        if !offering {
            brief = PlanBrief()
            offers = []
            offerNote = nil
        }
        withAnimation(reduceMotion ? nil : .smooth(duration: 0.2)) {
            mode = .chat
            conversationID = UUID()
            turns = []
            draft = ""
        }
        onNewChat()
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

    /// Bold and bullet lists from the reply. Anything the parser can't read shows as plain text.
    private static func formatted(_ text: String) -> AttributedString {
        let bulleted = text
            .components(separatedBy: "\n")
            .map { line in
                let trimmed = line.trimmingCharacters(in: .whitespaces)
                guard trimmed.hasPrefix("- ") || trimmed.hasPrefix("* ") else { return line }
                return "• " + trimmed.dropFirst(2)
            }
            .joined(separator: "\n")
        let options = AttributedString.MarkdownParsingOptions(interpretedSyntax: .inlineOnlyPreservingWhitespace)
        return (try? AttributedString(markdown: bulleted, options: options)) ?? AttributedString(text)
    }

    private static func apiHistory(_ turns: [ChatMessage]) -> [(role: String, text: String)] {
        turns.suffix(20).map { turn in
            var text = turn.text
            if let questions = turn.questions, !questions.isEmpty {
                let asked = questions.map { "\($0.prompt) [\($0.options.joined(separator: ", "))]" }.joined(separator: "; ")
                text += "\nasked_questions: " + asked
            }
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

/// Pins a bar to the top or bottom edge. On iOS 26 it is a system bar, so content scrolling under it
/// gets Apple's soft blur at that edge. Earlier systems reserve the space without the blur.
private struct EdgeBar<Bar: View>: ViewModifier {
    var edge: VerticalEdge
    @ViewBuilder var bar: () -> Bar

    func body(content: Content) -> some View {
        if #available(iOS 26, *) {
            content
                .safeAreaBar(edge: edge, spacing: 0, content: bar)
                .scrollEdgeEffectStyle(.soft, for: edge == .top ? .top : .bottom)
        } else {
            content.safeAreaInset(edge: edge, spacing: 0, content: bar)
        }
    }
}

/// A round control in iOS liquid glass, with no extra stroke.
struct GlassCircleButton: View {
    var symbol: String
    var label: String
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 17, weight: .medium))
                .foregroundStyle(Theme.textPrimary)
                .frame(width: PlannerModeSwitch.height, height: PlannerModeSwitch.height)
                .modifier(CircleGlass())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }
}

private struct CircleGlass: ViewModifier {
    func body(content: Content) -> some View {
        if #available(iOS 26, *) {
            content.glassEffect(.regular.interactive(), in: Circle())
        } else {
            content.background(.regularMaterial, in: Circle())
        }
    }
}

private struct PillGlass: ViewModifier {
    func body(content: Content) -> some View {
        if #available(iOS 26, *) {
            content.glassEffect(.regular.interactive(), in: Capsule())
        } else {
            content.background(Theme.fill, in: Capsule())
        }
    }
}

/// The composer. Same liquid glass as Grok's input, with no stroke on top.
private struct ComposerGlass: ViewModifier {
    private static let shape = RoundedRectangle(cornerRadius: 28, style: .continuous)
    private static let tint = Color(uiColor: UIColor { traits in
        traits.userInterfaceStyle == .dark
            ? UIColor(white: 0, alpha: 0.2)
            : UIColor(white: 1, alpha: 0.6)
    })

    func body(content: Content) -> some View {
        if #available(iOS 26, *) {
            content.glassEffect(.regular.tint(Self.tint), in: Self.shape)
        } else {
            content
                .background(.regularMaterial, in: Self.shape)
                .shadow(color: .black.opacity(0.08), radius: 16, y: 6)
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

/// Interactive clarifying questions card in Chat mode. Uses `XChip` for selectable options and
/// submits the user's picks as their next message.
private struct ChatQuestionCard: View {
    var questions: [ChatQuestion]
    var chinese: Bool
    var onSubmit: (String) -> Void

    @State private var selections: [String: [String]] = [:]

    private var hasSelection: Bool {
        questions.contains { !(selections[$0.id] ?? []).isEmpty }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            ForEach(Array(questions.enumerated()), id: \.element.id) { index, question in
                VStack(alignment: .leading, spacing: 8) {
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Text(question.prompt)
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(Theme.textPrimary)
                            .fixedSize(horizontal: false, vertical: true)
                        if question.multiSelect {
                            Text(chinese ? zh("可多選") : "Multi")
                                .font(.caption)
                                .foregroundStyle(Theme.textSecondary)
                        }
                    }
                    ChatChipFlow(spacing: 8) {
                        ForEach(question.options, id: \.self) { option in
                            let selected = (selections[question.id] ?? []).contains(option)
                            XChip(option, selected: selected) {
                                toggle(option, in: question)
                            }
                        }
                    }
                }
                if index < questions.count - 1 {
                    Hairline()
                }
            }
            InkButton(
                chinese ? zh("送出選擇") : "Continue",
                symbol: "arrow.right",
                size: .compact
            ) {
                submit()
            }
            .disabled(!hasSelection)
            .opacity(hasSelection ? 1 : 0.4)
            .padding(.top, 2)
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.surface, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(Theme.separator, lineWidth: 1)
        )
    }

    private func toggle(_ option: String, in question: ChatQuestion) {
        UISelectionFeedbackGenerator().selectionChanged()
        var current = selections[question.id] ?? []
        if question.multiSelect {
            if let existing = current.firstIndex(of: option) {
                current.remove(at: existing)
            } else {
                current.append(option)
            }
        } else {
            current = current == [option] ? [] : [option]
        }
        selections[question.id] = current
    }

    private func submit() {
        let separator = chinese ? "、" : ", "
        let parts = questions.compactMap { question -> String? in
            let picked = selections[question.id] ?? []
            guard !picked.isEmpty else { return nil }
            return picked.joined(separator: separator)
        }
        guard !parts.isEmpty else { return }
        onSubmit(parts.joined(separator: " · "))
    }
}

/// Wrapping horizontal flow layout for selectable option chips.
private struct ChatChipFlow: Layout {
    var spacing: CGFloat = 8

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let maxWidth = proposal.width ?? .infinity
        var x: CGFloat = 0
        var y: CGFloat = 0
        var rowHeight: CGFloat = 0
        var totalWidth: CGFloat = 0
        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if x > 0, x + size.width > maxWidth {
                x = 0
                y += rowHeight + spacing
                rowHeight = 0
            }
            totalWidth = max(totalWidth, x + size.width)
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
        }
        return CGSize(width: min(maxWidth, totalWidth), height: y + rowHeight)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX
        var y = bounds.minY
        var rowHeight: CGFloat = 0
        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if x > bounds.minX, x + size.width > bounds.maxX {
                x = bounds.minX
                y += rowHeight + spacing
                rowHeight = 0
            }
            subview.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(size))
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
        }
    }
}

#Preview {
    PlannerScreen(onOpenPlan: { _ in }, session: PlanSession())
}
