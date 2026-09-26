import AVFoundation
import MapKit
import Speech
import SwiftUI
import WTCore
import WTDesignSystem
import WTMap

private let voiceButtonColor = Color(hex: 0x0B2F8F)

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
        .onAppear { shown = true }
        .onDisappear { voice.stop() }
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

            Button(action: voice.toggle) {
                Image(systemName: voice.isListening ? "stop.fill" : "mic.fill")
                    .font(.body.weight(.bold))
                    .foregroundStyle(.white)
                    .frame(width: 54, height: 54)
                    .background(voiceButtonColor, in: Circle())
                    .contentTransition(.symbolEffect(.replace))
                    .symbolEffect(.pulse, options: .repeating, isActive: voice.isListening && !reduceMotion)
            }
            .buttonStyle(SoftPress())
            .accessibilityLabel(voice.isListening
                ? (asksInChinese ? "停止語音" : "Stop voice input")
                : (asksInChinese ? "語音輸入" : "Voice input"))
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
            let text = voice.completedTranscript.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !text.isEmpty else { return }
            pick(text)
        }
    }

    private func pick(_ raw: String) {
        let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        prompt = text
        voice.stop()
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
    var onPick: (String) -> Void
    var onClose: () -> Void
    @State private var completer = PlaceCompleter()
    @State private var recents = RecentSearches.load()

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

            ScrollView {
                VStack(alignment: .leading, spacing: 28) {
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
                            .disabled(recents.isEmpty)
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
                                }
                            }
                        }
                    }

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
                .padding(.top, 18)
            }
            .scrollDismissesKeyboard(.interactively)
        }
        .padding(.horizontal, 16)
        .padding(.top, 4)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(Theme.background)
        .safeAreaInset(edge: .bottom) {
            voicePill
                .padding(.bottom, 6)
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
        .onLongPressGesture(minimumDuration: 0.15, pressing: { pressing in
            if pressing, !voice.isListening { voice.toggle() }
            if !pressing, voice.isListening { voice.toggle() }
        }, perform: {})
        .accessibilityLabel(asksInChinese ? "按住問" : "Hold to ask, answer all")
        .accessibilityAddTraits(.isButton)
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

private struct KeyboardSearchField: UIViewRepresentable {
    @Binding var text: String
    var placeholder: String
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
        guard !context.coordinator.didFocus else { return }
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

    @ObservationIgnored private let recognizer = SFSpeechRecognizer(locale: .current) ?? SFSpeechRecognizer(locale: Locale(identifier: "en-HK"))
    @ObservationIgnored private let engine = AVAudioEngine()
    @ObservationIgnored private let buffers = SpeechBufferForwarder()
    @ObservationIgnored private var task: SFSpeechRecognitionTask?
    @ObservationIgnored private var tapInstalled = false
    @ObservationIgnored private var session = 0
    @ObservationIgnored private var published = ""

    func toggle() {
        if isListening {
            finish()
        } else {
            askAndStart()
        }
    }

    func stop() {
        session += 1
        teardown(endAudio: false)
    }

    private func finish() {
        let text = transcript
        session += 1
        teardown(endAudio: true)
        let session = session
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(450))
            guard session == self.session else { return }
            self.publish(text)
        }
    }

    private func publish(_ fallback: String) {
        let text = (transcript.isEmpty ? fallback : transcript).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, text != published else { return }
        published = text
        completedTranscript = text
        completion += 1
    }

    private func teardown(endAudio: Bool) {
        isListening = false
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

    func setRequest(_ request: SFSpeechAudioBufferRecognitionRequest?) {
        lock.lock()
        self.request = request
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
        lock.unlock()
        current?.append(buffer)
    }
}
