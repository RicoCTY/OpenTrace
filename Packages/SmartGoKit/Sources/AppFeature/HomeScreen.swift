import AVFoundation
import MapKit
import Speech
import SwiftUI
import UIKit
import WTCore
import WTDesignSystem
import WTMap

private let voiceButtonColor = Color(hex: 0x0B2F8F)
private let voiceWaveColor = Color(hex: 0xFF3347)

struct HomeScreen: View {
    var name: String
    var plans: [Itinerary]
    @Binding var searchNotice: String
    var onOpenPlan: () -> Void
    var onExplore: () -> Void
    var onRoutes: () -> Void
    var onAccount: () -> Void
    var onSearch: (String) -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.locale) private var locale
    @State private var shown = false
    @State private var prompt = ""
    @State private var invitation = 0
    @State private var showSearch = false
    @State private var voiceCover = false
    @State private var voiceHolding = false
    @State private var voiceWillCancel = false
    @State private var voice = RouteVoiceInput()

    private var asksInChinese: Bool {
        locale.language.languageCode == .chinese
    }

    private var calendar: Calendar { Calendar.current }
    private var upcoming: [Itinerary] {
        let today = calendar.startOfDay(for: Date())
        return plans
            .filter { calendar.startOfDay(for: $0.createdAt) >= today }
            .sorted { $0.createdAt < $1.createdAt }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                header.rise(shown: shown, index: 0, reduceMotion: reduceMotion)
                placeAndSearch.rise(shown: shown, index: 1, reduceMotion: reduceMotion)
                shortcuts.rise(shown: shown, index: 2, reduceMotion: reduceMotion)
                forYou.rise(shown: shown, index: 3, reduceMotion: reduceMotion)
                banner.rise(shown: shown, index: 4, reduceMotion: reduceMotion)
            }
            .padding(.top, 8)
            .padding(.bottom, 28)
        }
        .background(Theme.background)
        .toolbar(voiceCover ? .hidden : .visible, for: .tabBar)
        .onAppear { shown = true }
        .onDisappear { voice.stop() }
        .overlay {
            PlaceSearchPage(
                text: $prompt,
                suggestions: invitations,
                notice: searchNotice,
                voice: voice,
                asksInChinese: asksInChinese,
                recording: true,
                focusField: false,
                waveformLive: voiceCover,
                willCancel: voiceWillCancel,
                onPick: { pick($0) },
                onClose: {
                    voice.stop()
                    voiceCover = false
                }
            )
            .opacity(voiceCover ? 1 : 0)
            .allowsHitTesting(false)
            .accessibilityHidden(!voiceCover)
            .animation(reduceMotion ? nil : .easeOut(duration: 0.16), value: voiceCover)
        }
        .fullScreenCover(isPresented: $showSearch) {
            PlaceSearchPage(
                text: $prompt,
                suggestions: invitations,
                notice: searchNotice,
                voice: voice,
                asksInChinese: asksInChinese,
                onPick: { pick($0) },
                onClose: { showSearch = false }
            )
        }
    }

    private var header: some View {
        HStack(alignment: .center, spacing: 12) {
            Text("Hello \(name)")
                .font(.title.bold())
                .foregroundStyle(Theme.textPrimary)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .accessibilityLabel("Hello \(name)")
            Spacer(minLength: 8)
            iconButton("bell", label: "Account", showsDot: !upcoming.isEmpty, action: onAccount)
            iconButton("bookmark", label: "Routes", showsDot: false, action: onRoutes)
            Button(action: onAccount) {
                Image(systemName: "person.fill")
                    .font(.body.weight(.semibold))
                    .foregroundStyle(Theme.textPrimary)
                    .frame(width: 40, height: 40)
                    .background(Theme.surface, in: Circle())
            }
            .buttonStyle(SoftPress())
            .accessibilityLabel("Account")
        }
        .padding(.horizontal, 20)
    }

    private var placeAndSearch: some View {
        ZStack(alignment: .bottom) {
            placeCard
                .padding(.bottom, 28)
            searchBar
                .padding(.horizontal, 16)
        }
        .padding(.horizontal, 20)
    }

    private var placeCard: some View {
        Button {
            showSearch = true
        } label: {
            VStack(alignment: .leading, spacing: 8) {
                Text(asksInChinese ? "今日想去哪裏玩？" : "Where do you want to go?")
                    .font(.title2.bold())
                    .foregroundStyle(.white)
                    .fixedSize(horizontal: false, vertical: true)
                Text(asksInChinese ? "我陪你走。" : "I'll walk with you.")
                    .font(.subheadline)
                    .foregroundStyle(.white.opacity(0.92))
            }
            .padding(18)
            .padding(.trailing, 120)
            .frame(maxWidth: .infinity, minHeight: 176, alignment: .topLeading)
            .background(alignment: .trailing) {
                Image("HomeAsk", bundle: .main)
                    .resizable()
                    .scaledToFill()
                    .accessibilityHidden(true)
            }
            .background(Color(hex: 0x1A5CFF))
            .clipShape(RoundedRectangle(cornerRadius: 26, style: .continuous))
        }
        .buttonStyle(SoftPress())
        .accessibilityLabel(asksInChinese ? "今日想去哪裏玩？我陪你走。" : "Where do you want to go? I'll walk with you.")
        .accessibilityHint(asksInChinese ? "打開搜尋" : "Opens search")
    }

    private var invitations: [String] {
        if asksInChinese {
            ["東涌餐廳", "旅遊路線", "旺角", "維港散步", "銅鑼灣", "中環"]
        } else {
            ["Tung Chung restaurant", "A walking route", "Mong Kok", "Harbour walk", "Causeway Bay", "Central"]
        }
    }

    private var fieldPrompt: String {
        if voice.isListening { return asksInChinese ? "聽緊…" : "Listening…" }
        switch voice.notice {
        case .permission: return asksInChinese ? "請允許麥克風" : "Allow the microphone"
        case .unavailable: return asksInChinese ? "而家未能用語音" : "Voice isn't available"
        case nil: return invitations[invitation % invitations.count]
        }
    }

    private var searchBar: some View {
        HStack(spacing: 10) {
            Button {
                showSearch = true
            } label: {
                HStack(spacing: 10) {
                    Image(systemName: "magnifyingglass")
                        .font(.body.weight(.semibold))
                        .foregroundStyle(Theme.textSecondary)
                        .accessibilityHidden(true)
                    Text(prompt.isEmpty ? fieldPrompt : prompt)
                        .font(.body)
                        .foregroundStyle(prompt.isEmpty ? Theme.textSecondary : Theme.textPrimary)
                        .lineLimit(1)
                        .id(fieldPrompt)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .padding(.horizontal, 16)
                .frame(maxWidth: .infinity, minHeight: 54)
                .background(Theme.surfaceElevated, in: Capsule())
                .overlay { searchGlow }
            }
            .buttonStyle(.plain)
            .accessibilityLabel(asksInChinese ? "搜尋地方" : "Search a place")
            .task(id: reduceMotion) { await cycleInvitations() }

            voiceButton
        }
        .shadow(color: .black.opacity(0.12), radius: 16, y: 8)
        .overlay(alignment: .bottomLeading) {
            if !searchNotice.isEmpty {
                Text(searchNotice)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Theme.danger)
                    .padding(.leading, 18)
                    .offset(y: 22)
            }
        }
        .onChange(of: voice.transcript) { _, text in
            guard !text.isEmpty else { return }
            prompt = text
        }
        .onChange(of: voice.completion) { _, _ in
            guard !voiceHolding else { return }
            let text = voice.completedTranscript.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !text.isEmpty else { return }
            pick(text)
        }
    }

    private var voiceButton: some View {
        Image(systemName: voice.isListening && !voiceCover ? "stop.fill" : "mic.fill")
            .font(.body.weight(.bold))
            .foregroundStyle(.white)
            .frame(width: 54, height: 54)
            .background(voiceButtonColor, in: Circle())
            .contentTransition(.symbolEffect(.replace))
            .symbolEffect(.pulse, options: .repeating, isActive: voice.isListening && !voiceCover && !reduceMotion)
            .scaleEffect(voiceHolding ? 0.96 : 1)
            .contentShape(Circle())
            .highPriorityGesture(voicePress)
            .accessibilityAddTraits(.isButton)
            .accessibilityLabel(asksInChinese ? "語音輸入" : "Voice input")
            .accessibilityHint(asksInChinese ? "按住說話，鬆開送出，向上滑取消" : "Hold to speak. Release to send, swipe up to cancel")
            .accessibilityAction(.default) { voice.toggle() }
    }

    private var voicePress: some Gesture {
        DragGesture(minimumDistance: 0, coordinateSpace: .local)
            .onChanged { value in
                if !voiceHolding {
                    voiceHolding = true
                    voiceWillCancel = false
                    voice.beginHold()
                    prompt = ""
                    voiceCover = true
                    if !voice.isListening { voice.toggle() }
                }
                let cancel = value.translation.height < -72
                if cancel != voiceWillCancel, cancel {
                    UIImpactFeedbackGenerator(style: .rigid).impactOccurred()
                }
                voiceWillCancel = cancel
            }
            .onEnded { _ in
                let cancel = voiceWillCancel
                voiceHolding = false
                voiceWillCancel = false
                if cancel {
                    voice.stop()
                    voiceCover = false
                    return
                }
                voice.finish()
                Task { @MainActor in
                    try? await Task.sleep(for: .milliseconds(800))
                    guard voiceCover, !voiceHolding else { return }
                    let spoken = voice.transcript.trimmingCharacters(in: .whitespacesAndNewlines)
                    let done = voice.completedTranscript.trimmingCharacters(in: .whitespacesAndNewlines)
                    if spoken.isEmpty, done.isEmpty { voiceCover = false }
                }
            }
    }

    private func pick(_ raw: String) {
        let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        prompt = text
        voice.stop()
        voiceCover = false
        voiceHolding = false
        showSearch = false
        onSearch(text)
    }

    private var searchGlow: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30.0, paused: reduceMotion)) { context in
            let turn = reduceMotion ? 0 : context.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 4) / 4
            Capsule()
                .strokeBorder(
                    AngularGradient(
                        colors: [
                            Color(hex: 0x1A5CFF),
                            Color(hex: 0x7EC8FF),
                            Color.white,
                            Color(hex: 0x1A5CFF),
                        ],
                        center: .center,
                        angle: .degrees(turn * 360)
                    ),
                    lineWidth: 1.5
                )
        }
        .allowsHitTesting(false)
    }

    private func cycleInvitations() async {
        guard !reduceMotion else { return }
        while !Task.isCancelled {
            try? await Task.sleep(for: .seconds(3.2))
            guard !Task.isCancelled, prompt.isEmpty, !voice.isListening, !showSearch else { continue }
            withAnimation(.easeInOut(duration: 0.45)) {
                invitation = (invitation + 1) % invitations.count
            }
        }
    }

    private var shortcuts: some View {
        HStack(spacing: 8) {
            shortcut("Explore", image: "IconExplore", action: onExplore)
            shortcut("Plan", image: "IconPlan", action: onOpenPlan)
            shortcut("Routes", image: "IconRoutes", action: onRoutes)
            shortcut("Walk", image: "IconWalk", action: onExplore)
        }
        .padding(.horizontal, 20)
        .padding(.top, 6)
    }

    private var forYou: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("For you")
                    .font(.title3.bold())
                    .foregroundStyle(Theme.textPrimary)
                    .accessibilityAddTraits(.isHeader)
                Spacer()
                Button(action: onRoutes) {
                    HStack(spacing: 2) {
                        Text("View all")
                        Image(systemName: "chevron.right")
                            .font(.caption.weight(.bold))
                    }
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Theme.textSecondary)
                    .frame(minHeight: 44)
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 20)

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 12) {
                    if let plan = upcoming.first {
                        walkCard(
                            place: "Today",
                            title: plan.title,
                            line: plan.summary,
                            meta: "\(plan.durationMin) min",
                            colors: [Color(hex: 0x1A5CFF), Color(hex: 0x7EC8FF)],
                            action: onOpenPlan
                        )
                    }
                    walkCard(
                        place: "Central · Hong Kong",
                        title: "Harbour loop",
                        line: "Colour the blocks along the water.",
                        meta: "2h · Walk",
                        colors: [Color(hex: 0x0E7490), Color(hex: 0x5EEAD4)],
                        action: onExplore
                    )
                    walkCard(
                        place: "Hong Kong",
                        title: "A shared route",
                        line: "Follow a walk someone already published.",
                        meta: "Routes",
                        colors: [Color(hex: 0x1D4ED8), Color(hex: 0x93C5FD)],
                        action: onRoutes
                    )
                }
                .padding(.horizontal, 20)
            }
        }
    }

    private var banner: some View {
        Button(action: onExplore) {
            HStack(alignment: .bottom) {
                VStack(alignment: .leading, spacing: 6) {
                    Text("A city worth crossing")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.white.opacity(0.8))
                    Text("Hong Kong is wide.\nGo walk it.")
                        .font(.title2.bold())
                        .foregroundStyle(.white)
                }
                Spacer(minLength: 12)
                Image(systemName: "arrow.right")
                    .font(.headline.weight(.bold))
                    .foregroundStyle(.white)
                    .frame(width: 44, height: 44)
                    .background(.white.opacity(0.18), in: Circle())
            }
            .padding(18)
            .frame(maxWidth: .infinity, minHeight: 120, alignment: .leading)
            .background(
                LinearGradient(
                    colors: [Color(hex: 0x0F2744), Color(hex: 0x1A5CFF)],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                ),
                in: RoundedRectangle(cornerRadius: 24, style: .continuous)
            )
        }
        .buttonStyle(SoftPress())
        .padding(.horizontal, 20)
        .accessibilityLabel("Hong Kong is wide. Go walk it.")
    }

    private func shortcut(_ title: String, image: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Image(image, bundle: .main)
                    .resizable()
                    .scaledToFill()
                    .frame(width: 28, height: 28)
                    .clipShape(Circle())
                    .accessibilityHidden(true)
                Text(title)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Theme.textPrimary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            .frame(maxWidth: .infinity, minHeight: 44)
            .padding(.horizontal, 8)
            .background(Theme.surfaceElevated, in: Capsule())
            .shadow(color: .black.opacity(0.05), radius: 8, y: 3)
        }
        .buttonStyle(SoftPress())
        .accessibilityLabel(title)
    }

    private func walkCard(place: String, title: String, line: String, meta: String, colors: [Color], action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 10) {
                ZStack(alignment: .bottomLeading) {
                    LinearGradient(colors: colors, startPoint: .topLeading, endPoint: .bottomTrailing)
                    VStack(alignment: .leading, spacing: 6) {
                        Text(place)
                            .font(.caption.weight(.semibold))
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                            .background(.black.opacity(0.28), in: Capsule())
                        Text(title)
                            .font(.title3.bold())
                            .lineLimit(2)
                    }
                    .foregroundStyle(.white)
                    .padding(14)
                }
                .frame(height: 132)
                .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))

                Text(line)
                    .font(.subheadline)
                    .foregroundStyle(Theme.textSecondary)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
                Text(meta)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Theme.brandText)
            }
            .padding(10)
            .frame(width: 250, alignment: .leading)
            .background(Theme.surface, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
        }
        .buttonStyle(SoftPress())
        .accessibilityLabel("\(title). \(line)")
    }

    private func iconButton(_ symbol: String, label: String, showsDot: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.body.weight(.semibold))
                .foregroundStyle(Theme.textPrimary)
                .frame(width: 44, height: 44)
                .overlay(alignment: .topTrailing) {
                    if showsDot {
                        Circle()
                            .fill(Theme.danger)
                            .frame(width: 8, height: 8)
                            .offset(x: -8, y: 10)
                            .accessibilityHidden(true)
                    }
                }
        }
        .buttonStyle(SoftPress())
        .accessibilityLabel(label)
    }
}

private struct SoftPress: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .animation(.spring(duration: 0.22), value: configuration.isPressed)
    }
}

private extension View {
    func rise(shown: Bool, index: Int, reduceMotion: Bool) -> some View {
        opacity(shown || reduceMotion ? 1 : 0)
            .offset(y: shown || reduceMotion ? 0 : 14)
            .animation(reduceMotion ? nil : .spring(duration: 0.48).delay(Double(index) * 0.06), value: shown)
    }
}

private struct PlaceSearchPage: View {
    @Binding var text: String
    var suggestions: [String]
    var notice: String
    var voice: RouteVoiceInput
    var asksInChinese: Bool
    var recording = false
    var focusField = true
    var waveformLive = true
    var willCancel = false
    var onPick: (String) -> Void
    var onClose: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var completer = PlaceCompleter()
    @State private var recents = RecentSearches.load()
    @State private var holding = false
    @State private var holdingCancel = false

    private var showRecording: Bool { recording || holding }
    private var canceling: Bool { recording ? willCancel : holdingCancel }
    private var voiceStatus: String? {
        switch voice.notice {
        case .permission: return asksInChinese ? "請允許麥克風" : "Allow the microphone"
        case .unavailable: return asksInChinese ? "而家未能用語音" : "Voice isn't available"
        case nil: return nil
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
                Button(action: onClose) {
                    Image(systemName: "chevron.left")
                        .font(.body.weight(.medium))
                        .foregroundStyle(Theme.textPrimary)
                        .frame(width: 36, height: 44)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(asksInChinese ? "返回" : "Back")

                HStack(spacing: 8) {
                    KeyboardSearchField(
                        text: $text,
                        placeholder: asksInChinese ? "搜尋地方" : "Search a place",
                        autofocus: focusField && !recording,
                        onSubmit: { choose(text) }
                    )
                    .frame(maxWidth: .infinity)
                    .frame(height: 22)
                    Image(systemName: "magnifyingglass")
                        .font(.body.weight(.medium))
                        .foregroundStyle(Theme.textSecondary)
                        .accessibilityHidden(true)
                }
                .padding(.horizontal, 14)
                .frame(height: 40)
                .frame(maxWidth: .infinity)
                .background(Theme.surface, in: Capsule())

                Button { choose(text) } label: {
                    Text(asksInChinese ? "搜尋" : "Search")
                        .font(.body)
                        .foregroundStyle(Theme.textPrimary)
                        .frame(minHeight: 44)
                }
                .buttonStyle(.plain)
            }
            .frame(height: 44)

            if !notice.isEmpty {
                Text(notice)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Theme.danger)
                    .padding(.top, 10)
            }

            if showRecording {
                recentSearches
                    .padding(.top, 18)
                VoiceAskPanel(
                    prompt: voice.transcript,
                    levels: voice.levels,
                    canceling: canceling,
                    status: voiceStatus,
                    asksInChinese: asksInChinese,
                    reduceMotion: reduceMotion || !waveformLive
                )
                .padding(.top, 14)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 28) {
                        recentSearches
                        discover
                    }
                    .padding(.top, 18)
                }
                .scrollDismissesKeyboard(.interactively)
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, 4)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(Theme.background)
        .safeAreaInset(edge: .bottom) {
            if !recording {
                voicePill
                    .opacity(holding ? 0 : 1)
                    .accessibilityHidden(holding)
                    .padding(.bottom, 6)
            }
        }
        .onChange(of: text) { _, new in completer.update(new) }
    }

    private var voicePill: some View {
        HStack(spacing: 8) {
            Image(systemName: "mic.fill")
                .font(.caption.weight(.bold))
                .foregroundStyle(.white)
                .frame(width: 22, height: 22)
                .background(voiceButtonColor, in: Circle())
            Text(voice.isListening
                ? (asksInChinese ? "聽緊…" : "Listening…")
                : (asksInChinese ? "按住問，我答你" : "Hold to ask, answer all"))
                .font(.subheadline)
                .foregroundStyle(Theme.textPrimary)
        }
        .padding(.leading, 8)
        .padding(.trailing, 14)
        .padding(.vertical, 8)
        .background(Theme.surface, in: Capsule())
        .overlay(Capsule().stroke(Theme.separator, lineWidth: 1))
        .contentShape(Capsule())
        .highPriorityGesture(pillPress)
        .accessibilityLabel(asksInChinese ? "按住問" : "Hold to ask, answer all")
        .accessibilityHint(asksInChinese ? "按住說話，鬆開送出，向上滑取消" : "Hold to speak. Release to send, swipe up to cancel")
        .accessibilityAddTraits(.isButton)
    }

    private var pillPress: some Gesture {
        DragGesture(minimumDistance: 0, coordinateSpace: .local)
            .onChanged { value in
                if !holding {
                    holding = true
                    holdingCancel = false
                    voice.beginHold()
                    if !voice.isListening { voice.toggle() }
                }
                let cancel = value.translation.height < -72
                if cancel != holdingCancel, cancel {
                    UIImpactFeedbackGenerator(style: .rigid).impactOccurred()
                }
                holdingCancel = cancel
            }
            .onEnded { _ in
                let cancel = holdingCancel
                holding = false
                holdingCancel = false
                if cancel {
                    voice.stop()
                } else {
                    voice.finish()
                }
            }
    }

    private var recentSearches: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(asksInChinese ? "最近搜尋" : "Recent searches")
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(Theme.textPrimary)
                Spacer()
                Button(action: clearRecents) {
                    Image(systemName: "trash")
                        .font(.body)
                        .foregroundStyle(Theme.textSecondary)
                        .frame(width: 44, height: 44)
                }
                .buttonStyle(.plain)
                .disabled(recents.isEmpty || recording)
                .accessibilityLabel(asksInChinese ? "清除最近搜尋" : "Clear recent searches")
            }
            if !visibleRecents.isEmpty {
                ChipWrap(spacing: 8) {
                    ForEach(visibleRecents, id: \.self) { item in
                        Button { choose(item) } label: {
                            Text(item)
                                .font(.subheadline)
                                .foregroundStyle(Theme.textPrimary)
                                .lineLimit(1)
                                .padding(.horizontal, 12)
                                .padding(.vertical, 8)
                                .background(Theme.surface, in: Capsule())
                                .overlay(Capsule().stroke(Theme.separator, lineWidth: 1))
                        }
                        .buttonStyle(.plain)
                        .disabled(recording)
                    }
                }
            }
        }
    }

    private var discover: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Text(asksInChinese ? "發現" : "Discover")
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(Theme.textPrimary)
                Spacer()
                Image(systemName: "ellipsis")
                    .font(.body.weight(.semibold))
                    .foregroundStyle(Theme.textSecondary)
                    .accessibilityHidden(true)
            }
            LazyVGrid(
                columns: [GridItem(.flexible(), alignment: .leading), GridItem(.flexible(), alignment: .leading)],
                alignment: .leading,
                spacing: 18
            ) {
                ForEach(discoverItems, id: \.self) { item in
                    Button { choose(item) } label: {
                        Text(item)
                            .font(.body)
                            .foregroundStyle(Theme.textPrimary)
                            .multilineTextAlignment(.leading)
                            .frame(maxWidth: .infinity, minHeight: 28, alignment: .leading)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    private var trimmed: String {
        text.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var visibleRecents: [String] {
        guard !trimmed.isEmpty else { return recents }
        return recents.filter { $0.localizedCaseInsensitiveContains(trimmed) }
    }

    private var discoverItems: [String] {
        if trimmed.isEmpty { return suggestions }
        let live = completer.results.map(\.title).filter { !$0.isEmpty }
        if !live.isEmpty { return Array(live.prefix(6)) }
        return suggestions.filter { $0.localizedCaseInsensitiveContains(trimmed) }
    }

    private func choose(_ raw: String) {
        let value = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !value.isEmpty else { return }
        recents.removeAll { $0.caseInsensitiveCompare(value) == .orderedSame }
        recents.insert(value, at: 0)
        recents = Array(recents.prefix(8))
        RecentSearches.save(recents)
        onPick(value)
    }

    private func clearRecents() {
        recents = []
        RecentSearches.save([])
    }
}

private struct ChipWrap: Layout {
    var spacing: CGFloat = 8

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? 0
        var x: CGFloat = 0
        var y: CGFloat = 0
        var rowHeight: CGFloat = 0
        for view in subviews {
            let size = view.sizeThatFits(.unspecified)
            if x > 0, x + size.width > width {
                x = 0
                y += rowHeight + spacing
                rowHeight = 0
            }
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
        }
        return CGSize(width: width, height: y + rowHeight)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX
        var y = bounds.minY
        var rowHeight: CGFloat = 0
        for view in subviews {
            let size = view.sizeThatFits(.unspecified)
            if x > bounds.minX, x + size.width > bounds.maxX {
                x = bounds.minX
                y += rowHeight + spacing
                rowHeight = 0
            }
            view.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(width: size.width, height: size.height))
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
        }
    }
}

private enum RecentSearches {
    private static let key = "recentPlaceSearches"

    static func load() -> [String] {
        UserDefaults.standard.stringArray(forKey: key) ?? []
    }

    static func save(_ values: [String]) {
        UserDefaults.standard.set(values, forKey: key)
    }
}

private struct VoiceAskPanel: View {
    var prompt: String
    var levels: [CGFloat]
    var canceling: Bool
    var status: String?
    var asksInChinese: Bool
    var reduceMotion: Bool

    private var placeholder: String {
        asksInChinese ? "隨便問…" : "Ask anything..."
    }

    private var caption: String {
        if canceling {
            return asksInChinese ? "鬆開取消" : "Release to cancel"
        }
        return asksInChinese ? "鬆開送出，向上滑取消" : "Release to send, swipe up to cancel"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(prompt.isEmpty ? placeholder : prompt)
                .font(.body)
                .foregroundStyle(prompt.isEmpty ? Theme.textSecondary : Theme.textPrimary)
                .lineLimit(4)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 18)
                .padding(.top, 22)

            Spacer(minLength: 20)

            VoiceWaveform(levels: levels, canceling: canceling, reduceMotion: reduceMotion)
                .frame(maxWidth: .infinity)
                .frame(height: 36)

            Text(status ?? caption)
                .font(.subheadline)
                .foregroundStyle(status == nil ? (canceling ? Theme.danger : Theme.textSecondary) : Theme.danger)
                .multilineTextAlignment(.center)
                .frame(maxWidth: .infinity)
                .padding(.top, 18)
                .padding(.horizontal, 18)

            Spacer(minLength: 28)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background {
            UnevenRoundedRectangle(topLeadingRadius: 28, bottomLeadingRadius: 0, bottomTrailingRadius: 0, topTrailingRadius: 28)
                .fill(Theme.surface)
        }
        .overlay(alignment: .bottom) {
            Ellipse()
                .fill(Color.primary.opacity(0.05))
                .frame(height: 180)
                .offset(y: 90)
                .allowsHitTesting(false)
        }
        .clipShape(UnevenRoundedRectangle(topLeadingRadius: 28, bottomLeadingRadius: 0, bottomTrailingRadius: 0, topTrailingRadius: 28))
        .accessibilityElement(children: .combine)
        .accessibilityLabel(prompt.isEmpty ? "\(placeholder). \(caption)" : "\(prompt). \(caption)")
    }
}

private struct VoiceWaveform: View {
    var levels: [CGFloat]
    var canceling: Bool
    var reduceMotion: Bool

    private let count = 40

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30.0, paused: reduceMotion)) { context in
            HStack(alignment: .center, spacing: 3) {
                ForEach(0..<count, id: \.self) { index in
                    Capsule(style: .continuous)
                        .fill(canceling ? Color(hex: 0x8E8E93) : voiceWaveColor)
                        .frame(width: 2.5, height: height(for: index, at: context.date))
                }
            }
            .frame(maxWidth: 210)
        }
        .accessibilityHidden(true)
    }

    private func height(for index: Int, at date: Date) -> CGFloat {
        let x = CGFloat(index) / CGFloat(count - 1)
        let envelope = CGFloat(0.62 + 0.38 * sin(Double(x) * .pi))
        let sample = levels.isEmpty ? 0.28 : levels[min(index, levels.count - 1)]
        let time = reduceMotion ? 0 : date.timeIntervalSinceReferenceDate
        let wobble = reduceMotion ? 0 : CGFloat(sin(time * 7 + Double(index) * 0.5)) * 0.12
        let energy = 0.42 + 0.58 * sample + wobble
        return max(4, 4 + 20 * envelope * energy)
    }
}

private struct KeyboardSearchField: UIViewRepresentable {
    @Binding var text: String
    var placeholder: String
    var autofocus: Bool = true
    var onSubmit: () -> Void

    func makeUIView(context: Context) -> UITextField {
        let field = UITextField()
        field.placeholder = placeholder
        field.returnKeyType = .search
        field.autocorrectionType = .no
        field.clearButtonMode = .whileEditing
        field.font = .preferredFont(forTextStyle: .body)
        field.textColor = .label
        field.delegate = context.coordinator
        field.addTarget(context.coordinator, action: #selector(Coordinator.changed(_:)), for: .editingChanged)
        field.setContentHuggingPriority(.defaultLow, for: .horizontal)
        field.setContentHuggingPriority(.required, for: .vertical)
        field.setContentCompressionResistancePriority(.required, for: .vertical)
        return field
    }

    func sizeThatFits(_ proposal: ProposedViewSize, uiView: UITextField, context: Context) -> CGSize? {
        CGSize(width: proposal.width ?? 0, height: 22)
    }

    func updateUIView(_ field: UITextField, context: Context) {
        if field.text != text { field.text = text }
        context.coordinator.onSubmit = onSubmit
        field.placeholder = placeholder
        field.isUserInteractionEnabled = autofocus
        guard autofocus, !context.coordinator.didFocus else { return }
        context.coordinator.didFocus = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
            field.becomeFirstResponder()
        }
    }

    func makeCoordinator() -> Coordinator {
        Coordinator(text: $text, onSubmit: onSubmit)
    }

    final class Coordinator: NSObject, UITextFieldDelegate {
        var text: Binding<String>
        var onSubmit: () -> Void
        var didFocus = false

        init(text: Binding<String>, onSubmit: @escaping () -> Void) {
            self.text = text
            self.onSubmit = onSubmit
        }

        @objc func changed(_ field: UITextField) {
            text.wrappedValue = field.text ?? ""
        }

        func textFieldShouldReturn(_ textField: UITextField) -> Bool {
            onSubmit()
            return true
        }
    }
}

private struct PlaceSuggestion: Identifiable, Equatable {
    var id: String
    var title: String
    var subtitle: String
}

@MainActor
@Observable
private final class PlaceCompleter: NSObject, MKLocalSearchCompleterDelegate {
    var results: [PlaceSuggestion] = []
    @ObservationIgnored private let completer = MKLocalSearchCompleter()

    override init() {
        super.init()
        completer.delegate = self
        completer.region = MapState.hongKong
        completer.resultTypes = [.address, .pointOfInterest, .query]
    }

    func update(_ query: String) {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            results = []
            completer.queryFragment = ""
            return
        }
        completer.queryFragment = trimmed
    }

    nonisolated func completerDidUpdateResults(_ completer: MKLocalSearchCompleter) {
        let rows = completer.results.map {
            PlaceSuggestion(id: "\($0.title)|\($0.subtitle)", title: $0.title, subtitle: $0.subtitle)
        }
        Task { @MainActor in
            self.results = rows
        }
    }

    nonisolated func completer(_ completer: MKLocalSearchCompleter, didFailWithError error: Error) {}
}

private enum VoiceNotice {
    case permission
    case unavailable
}

@MainActor
@Observable
private final class RouteVoiceInput {
    var isListening = false
    var transcript = ""
    var notice: VoiceNotice?
    var completedTranscript = ""
    var completion = 0
    var deferSend = false
    var levels = RouteVoiceInput.idleLevels()

    @ObservationIgnored private let recognizer = SFSpeechRecognizer(locale: .current) ?? SFSpeechRecognizer(locale: Locale(identifier: "en-HK"))
    @ObservationIgnored private let engine = AVAudioEngine()
    @ObservationIgnored private let buffers = SpeechBufferForwarder()
    @ObservationIgnored private var task: SFSpeechRecognitionTask?
    @ObservationIgnored private var tapInstalled = false
    @ObservationIgnored private var session = 0
    @ObservationIgnored private var sendGeneration = 0
    @ObservationIgnored private var published = ""

    func toggle() {
        if isListening {
            finish()
        } else {
            askAndStart()
        }
    }

    func beginHold() {
        sendGeneration += 1
        deferSend = true
    }

    func stop() {
        deferSend = false
        sendGeneration += 1
        session += 1
        teardown(endAudio: false)
    }

    func pushLevel(_ power: CGFloat) {
        guard isListening else { return }
        var next = levels
        if next.count >= 40 { next.removeFirst(next.count - 39) }
        next.append(min(1, max(0.08, power)))
        levels = next
    }

    static func idleLevels() -> [CGFloat] {
        (0..<40).map { index in
            let x = Double(index) / 39
            return 0.22 + 0.16 * sin(x * .pi * 3)
        }
    }

    func finish() {
        let text = transcript
        let generation = sendGeneration
        session += 1
        teardown(endAudio: true)
        let session = session
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(450))
            guard session == self.session, generation == self.sendGeneration else { return }
            self.deferSend = false
            self.publish(text)
        }
    }

    private func publish(_ fallback: String) {
        guard !deferSend else { return }
        let text = (transcript.isEmpty ? fallback : transcript).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, text != published else { return }
        published = text
        completedTranscript = text
        completion += 1
    }

    private func teardown(endAudio: Bool) {
        isListening = false
        buffers.setLevelHandler(nil)
        if engine.isRunning { engine.stop() }
        if tapInstalled {
            engine.inputNode.removeTap(onBus: 0)
            tapInstalled = false
        }
        if endAudio {
            buffers.endAudio()
        } else {
            buffers.setRequest(nil)
            task?.cancel()
            task = nil
        }
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }

    private func askAndStart() {
        guard !isListening else { return }
        isListening = true
        notice = nil
        let session = session
        SFSpeechRecognizer.requestAuthorization { status in
            Task { @MainActor in
                guard session == self.session else { return }
                guard status == .authorized else {
                    self.isListening = false
                    self.notice = .permission
                    return
                }
                AVAudioApplication.requestRecordPermission { allowed in
                    Task { @MainActor in
                        guard session == self.session else { return }
                        guard allowed else {
                            self.isListening = false
                            self.notice = .permission
                            return
                        }
                        self.start()
                    }
                }
            }
        }
    }

    private func start() {
        guard let recognizer, recognizer.isAvailable else {
            isListening = false
            notice = .unavailable
            return
        }
        if tapInstalled {
            engine.inputNode.removeTap(onBus: 0)
            tapInstalled = false
        }
        let request = SFSpeechAudioBufferRecognitionRequest()
        request.shouldReportPartialResults = true
        request.taskHint = .dictation
        buffers.setRequest(request)
        buffers.setLevelHandler { [weak self] power in
            Task { @MainActor in
                self?.pushLevel(power)
            }
        }
        let audio = AVAudioSession.sharedInstance()
        do {
            try audio.setCategory(.playAndRecord, mode: .measurement, options: [.duckOthers, .defaultToSpeaker])
            try audio.setActive(true, options: .notifyOthersOnDeactivation)
            let node = engine.inputNode
            let format = node.outputFormat(forBus: 0)
            guard format.sampleRate > 0, format.channelCount > 0 else {
                notice = .unavailable
                return
            }
            let buffers = buffers
            node.installTap(onBus: 0, bufferSize: 1024, format: format) { buffer, _ in
                buffers.append(buffer)
            }
            tapInstalled = true
            engine.prepare()
            try engine.start()
        } catch {
            notice = .unavailable
            teardown(endAudio: false)
            return
        }
        isListening = true
        notice = nil
        transcript = ""
        published = ""
        levels = Self.idleLevels()
        let session = session
        task = recognizer.recognitionTask(with: request) { [weak self] result, error in
            let text = result?.bestTranscription.formattedString
            let code = (error as NSError?)?.code
            let cancelled = code == 216 || code == 301
            let finished = result?.isFinal == true || (error != nil && !cancelled)
            Task { @MainActor in
                guard let self, session == self.session else { return }
                if let text, !text.isEmpty {
                    self.transcript = text
                }
                guard finished else { return }
                self.publish(text ?? "")
                self.teardown(endAudio: false)
            }
        }
    }
}

private final class SpeechBufferForwarder: @unchecked Sendable {
    private let lock = NSLock()
    private var request: SFSpeechAudioBufferRecognitionRequest?
    private var onLevel: (@Sendable (CGFloat) -> Void)?
    private var lastLevel = CFAbsoluteTime(0)

    func setRequest(_ request: SFSpeechAudioBufferRecognitionRequest?) {
        lock.lock()
        self.request = request
        lock.unlock()
    }

    func setLevelHandler(_ handler: (@Sendable (CGFloat) -> Void)?) {
        lock.lock()
        onLevel = handler
        lock.unlock()
    }

    func endAudio() {
        lock.lock()
        let current = request
        lock.unlock()
        current?.endAudio()
    }

    func append(_ buffer: AVAudioPCMBuffer) {
        lock.lock()
        let current = request
        let handler = onLevel
        let now = CFAbsoluteTimeGetCurrent()
        let emit = handler != nil && now - lastLevel >= (1.0 / 30.0)
        if emit { lastLevel = now }
        lock.unlock()
        current?.append(buffer)
        guard emit, let handler else { return }
        handler(Self.normalizedPower(buffer))
    }

    private static func normalizedPower(_ buffer: AVAudioPCMBuffer) -> CGFloat {
        guard buffer.format.commonFormat == .pcmFormatFloat32, let channels = buffer.floatChannelData else { return 0.18 }
        let frames = Int(buffer.frameLength)
        guard frames > 0 else { return 0.18 }
        let samples = channels[0]
        var sum: Float = 0
        let step = 8
        var counted = 0
        var index = 0
        while index < frames {
            let sample = samples[index]
            sum += sample * sample
            counted += 1
            index += step
        }
        let mean = sum / Float(max(1, counted))
        let decibels = 10 * log10f(mean + 1e-8)
        let normalized = (decibels + 48) / 36
        return CGFloat(min(1, max(0, normalized)))
    }
}
