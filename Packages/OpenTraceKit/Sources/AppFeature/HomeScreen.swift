import SwiftUI
import UIKit
import WTCore
import WTDesignSystem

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
                    if !keyboardUp {
                        promptChips
                            .transition(.opacity)
                    }
                }

                composer
            }

            if turns.isEmpty && !planning && !keyboardUp {
                Text(asksInChinese ? "今日想去邊？" : "Where do you want to go?")
                    .font(.title2.bold())
                    .foregroundStyle(Theme.textPrimary)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 32)
                    .offset(y: -36)
                    .allowsHitTesting(false)
                    .transition(.opacity)
            }
        }
        .background(Theme.background.ignoresSafeArea())
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillChangeFrameNotification)) { note in
            guard let frame = note.userInfo?[UIResponder.keyboardFrameEndUserInfoKey] as? CGRect else { return }
            let duration = note.userInfo?[UIResponder.keyboardAnimationDurationUserInfoKey] as? Double ?? 0.32
            let up = frame.minY < UIScreen.main.bounds.height - 1
            withAnimation(reduceMotion ? nil : .smooth(duration: duration)) {
                keyboardUp = up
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
        }
    }

    private var suggestionCards: some View {
        VStack(alignment: .leading, spacing: 10) {
            ForEach(suggestions, id: \.self) { suggestion in
                HStack(spacing: 0) {
                    Button {
                        send(suggestion)
                    } label: {
                        Text(suggestion)
                            .font(.subheadline)
                            .foregroundStyle(Theme.textPrimary)
                            .multilineTextAlignment(.leading)
                            .padding(.horizontal, 14)
                            .padding(.vertical, 12)
                            .background(Theme.surface, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                            .overlay {
                                RoundedRectangle(cornerRadius: 16, style: .continuous)
                                    .stroke(Theme.separator, lineWidth: 1)
                            }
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
                            .font(.body.weight(.medium))
                            .foregroundStyle(Theme.textPrimary)
                            .padding(.horizontal, 18)
                            .frame(minHeight: 48)
                            .background(Theme.surface, in: Capsule())
                            .overlay(Capsule().stroke(Theme.separator, lineWidth: 1))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(prompt)
                    .accessibilityHint(asksInChinese ? "貼到輸入框" : "Pastes into the message")
                }
            }
            .padding(.horizontal, 16)
        }
        .padding(.bottom, 4)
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
            .overlay {
                RoundedRectangle(cornerRadius: 22, style: .continuous)
                    .stroke(Theme.separator, lineWidth: 1)
            }
            .softShadow()
        }
        .buttonStyle(SoftPress())
        .accessibilityLabel("\(plan.title). \(Self.routeLine(plan, chinese: chinese))")
        .accessibilityHint(chinese ? "在地圖打開這條路線" : "Opens this route on the map")
    }

    private var composer: some View {
        HStack(alignment: keyboardUp ? .bottom : .center, spacing: 0) {
            composerField
                .padding(.leading, 18)
                .padding(.trailing, 8)
                .padding(.top, keyboardUp ? 16 : 0)
                .padding(.bottom, keyboardUp ? 14 : 0)
                .frame(maxWidth: .infinity, minHeight: keyboardUp ? 88 : nil, alignment: .topLeading)
            HStack(spacing: 0) {
                micIcon
                sendButton
                    .frame(width: keyboardUp ? 52 : 0, height: 52, alignment: .center)
                    .opacity(keyboardUp ? 1 : 0)
                    .clipped()
                    .allowsHitTesting(keyboardUp)
                    .accessibilityHidden(!keyboardUp)
            }
            .padding(.trailing, 8)
            .padding(.bottom, keyboardUp ? 8 : 0)
        }
        .padding(.vertical, keyboardUp ? 0 : 6)
        .background(Theme.surface, in: RoundedRectangle(cornerRadius: keyboardUp ? 28 : 26, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: keyboardUp ? 28 : 26, style: .continuous)
                .stroke(Theme.separator, lineWidth: 1)
        }
        .padding(.horizontal, 16)
        .padding(.top, 2)
        .padding(.bottom, keyboardUp ? 12 : 8)
        .frame(maxWidth: .infinity)
        .background(Theme.background)
    }

    private var composerField: some View {
        TextField(
            asksInChinese ? "講下想點行" : "Describe the walk you want",
            text: $draft,
            axis: .vertical
        )
        .font(.body)
        .lineLimit(keyboardUp ? 1...6 : 1...1)
        .focused($composerFocused)
    }

    private var micIcon: some View {
        Image(systemName: "mic")
            .font(.title2.weight(.medium))
            .foregroundStyle(Theme.textPrimary)
            .frame(width: 52, height: 52)
            .accessibilityHidden(true)
    }

    private var sendButton: some View {
        Button {
            send(draft)
        } label: {
            Image(systemName: "arrow.up")
                .font(.body.weight(.bold))
                .foregroundStyle(.white)
                .frame(width: 36, height: 36)
                .background(canSend ? Theme.brand : Theme.separator, in: Circle())
        }
        .buttonStyle(.plain)
        .disabled(!canSend)
        .accessibilityLabel(asksInChinese ? "送出" : "Send")
    }

    private func dismissKeyboard() {
        guard composerFocused else { return }
        composerFocused = false
    }

    private var canSend: Bool {
        !draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !planning
    }

    private var suggestions: [String] {
        if asksInChinese {
            ["情侶，兩小時，中環美食同景色", "一家人下午去赤柱", "一個人由旺角影到尖沙咀"]
        } else {
            ["Couple, 2 hours, food and views in Central", "Family afternoon in Stanley", "Solo photo walk from Mong Kok to Tsim Sha Tsui"]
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
        let existing = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        draft = existing.isEmpty ? prompt : "\(existing) \(prompt)"
        composerFocused = true
    }

    private func send(_ raw: String) {
        let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, !planning else { return }
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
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
