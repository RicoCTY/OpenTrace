import SwiftUI
import UIKit
import WTDesignSystem

struct AIMark: View {
    var size: CGFloat = 20

    var body: some View {
        Text("AI")
            .font(.system(size: size, weight: .black, design: .rounded))
            .tracking(-0.4)
            .foregroundStyle(Theme.brand)
            .accessibilityHidden(true)
    }
}

struct AIPlanFlow: View {
    var onClose: () -> Void = {}
    @Environment(\.locale) private var locale
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var step = 1
    @State private var area = ""
    @State private var areaQuery = ""
    @State private var showCalendar = false
    @State private var startDay: Date?
    @State private var startTime = AIPlanFlow.clock(hour: 10, minute: 0)
    @State private var endTime = AIPlanFlow.clock(hour: 18, minute: 0)
    @State private var holidays: [String: String] = [:]
    @State private var triedContinue = false
    @State private var pickedIDs: [String] = []
    @State private var companion: Companion?
    @State private var purpose: OutingPurpose?
    @State private var note = ""
    @State private var triedArea = false
    @State private var generating = false
    @State private var generation = 0
    @State private var showChat = false
    @State private var plan = AIPlanCard.empty
    @State private var messages: [AIChatMessage] = []
    @State private var draft = ""
    @State private var showAttach = false
    @State private var showMenu = false
    @State private var showDetail = false
    @FocusState private var areaFocused: Bool
    @FocusState private var composerFocused: Bool

    private var asksInChinese: Bool {
        locale.language.languageCode == .chinese
    }

    var body: some View {
        Group {
            if showChat {
                chatScreen
            } else {
                wizardScreen
            }
        }
        .background(Theme.background.ignoresSafeArea())
        .sheet(isPresented: $showCalendar) {
            DateTimeSheet(
                startDay: $startDay,
                holidays: holidays,
                asksInChinese: asksInChinese,
                onConfirm: { showCalendar = false }
            )
            .presentationDetents([.large])
            .presentationDragIndicator(.visible)
            .presentationBackground(Theme.surface)
        }
        .task(id: asksInChinese) {
            holidays = await HKPublicHolidayCalendar.shared.holidays(chinese: asksInChinese)
        }
        .sheet(isPresented: $showDetail) {
            PlanDetailSheet(plan: plan, asksInChinese: asksInChinese)
        }
    }

    private var wizardScreen: some View {
        VStack(spacing: 0) {
            progressHeader
                .padding(.horizontal, 8)
                .padding(.top, 4)
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    if step == 1 {
                        stepOne
                    } else if step == 2 {
                        stepTwo
                    } else {
                        stepThree
                    }
                }
                .padding(.horizontal, 20)
                .padding(.top, 18)
                .padding(.bottom, 12)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .scrollDismissesKeyboard(.interactively)
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            bottomBar
        }
    }

    private var progressHeader: some View {
        HStack(spacing: 8) {
            Button(action: back) {
                Image(systemName: "chevron.left")
                    .font(.body.weight(.semibold))
                    .foregroundStyle(Theme.textPrimary)
                    .frame(width: 44, height: 44)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(localized(asksInChinese, zh: "返回", en: "Back"))

            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule().fill(Theme.separator)
                    Capsule()
                        .fill(Theme.brand)
                        .frame(width: max(10, geo.size.width * CGFloat(step) / 3))
                }
            }
            .frame(height: 6)
            .accessibilityLabel(localized(asksInChinese, zh: "第 \(step) 步，共 3 步", en: "Step \(step) of 3"))

            Text("\(step)/3")
                .font(.subheadline.weight(.medium))
                .foregroundStyle(Theme.textSecondary)
                .monospacedDigit()
                .frame(width: 36, alignment: .trailing)
        }
    }

    private var stepOne: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(localized(asksInChinese, zh: "這次和誰去？", en: "Who are you going with?"))
                .font(.system(size: 28, weight: .bold))
                .foregroundStyle(Theme.textPrimary)
            FlowChips(spacing: 10) {
                ForEach(Companion.allCases) { item in
                    choiceChip(
                        title: item.title(asksInChinese),
                        symbol: item.symbol,
                        selected: companion == item
                    ) {
                        companion = item
                        UIImpactFeedbackGenerator(style: .light).impactOccurred()
                    }
                }
            }

            Text(localized(asksInChinese, zh: "這次的目的？", en: "What's this outing for?"))
                .font(.system(size: 28, weight: .bold))
                .foregroundStyle(Theme.textPrimary)
                .padding(.top, 8)
            FlowChips(spacing: 10) {
                ForEach(OutingPurpose.allCases) { item in
                    choiceChip(
                        title: item.title(asksInChinese),
                        symbol: item.symbol,
                        selected: purpose == item
                    ) {
                        purpose = item
                        UIImpactFeedbackGenerator(style: .light).impactOccurred()
                    }
                }
            }

            Text(localized(asksInChinese, zh: "什麼時候？", en: "When?"))
                .font(.system(size: 28, weight: .bold))
                .foregroundStyle(Theme.textPrimary)
                .padding(.top, 8)

            Text(localized(asksInChinese, zh: "日期", en: "Date"))
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(Theme.textSecondary)

            Button {
                showCalendar = true
            } label: {
                HStack(spacing: 10) {
                    Image(systemName: "calendar")
                        .font(.body.weight(.semibold))
                        .foregroundStyle(Theme.textSecondary)
                    Text(dateFieldTitle)
                        .font(.body)
                        .foregroundStyle(hasSchedule ? Theme.textPrimary : Theme.textSecondary)
                        .lineLimit(1)
                    Spacer(minLength: 0)
                }
            }
            .buttonStyle(.plain)
            .modifier(CapsuleField())
            .accessibilityHint(localized(asksInChinese, zh: "選擇一日", en: "Choose one day"))

            if let name = selectedHolidayName {
                Text(name)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Color(hex: 0xFF3B30))
                    .lineLimit(2)
            }

            Text(localized(asksInChinese, zh: "時間", en: "Time"))
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(Theme.textSecondary)
                .padding(.top, 4)

            HStack(spacing: 10) {
                timeField(localized(asksInChinese, zh: "由", en: "From"), selection: $startTime)
                timeField(localized(asksInChinese, zh: "至", en: "To"), selection: $endTime)
            }

            if let hint = stepOneHint {
                Text(hint)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Theme.danger)
            }
        }
    }

    private var areaField: some View {
        HStack(spacing: 10) {
            AIMark(size: 16)
            if area.isEmpty {
                TextField(localized(asksInChinese, zh: "輸入目的地", en: "Enter a destination"), text: $areaQuery)
                    .font(.body)
                    .focused($areaFocused)
                    .submitLabel(.done)
                    .onSubmit(commitTypedArea)
            } else {
                HStack(spacing: 6) {
                    Text(area)
                        .font(.body)
                        .lineLimit(1)
                    Button {
                        area = ""
                        areaQuery = ""
                        areaFocused = true
                    } label: {
                        Image(systemName: "xmark")
                            .font(.caption2.weight(.bold))
                            .frame(width: 22, height: 22)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(localized(asksInChinese, zh: "清除地區", en: "Clear area"))
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .background(Theme.background, in: Capsule())
                Spacer(minLength: 0)
            }
        }
        .modifier(CapsuleField())
    }

    private var stepTwo: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(localized(asksInChinese, zh: "想去哪裡？", en: "Where do you want to go?"))
                .font(.system(size: 28, weight: .bold))
                .foregroundStyle(Theme.textPrimary)

            areaField

            if area.isEmpty {
                Text(areaQuery.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                    ? localized(asksInChinese, zh: "熱門地區", en: "Popular areas")
                    : localized(asksInChinese, zh: "搜尋結果", en: "Results"))
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Theme.textSecondary)
                FlowChips(spacing: 8) {
                    ForEach(visibleAreas) { item in
                        areaChip(item.title(asksInChinese)) { selectArea(item) }
                    }
                    if let custom = customAreaTitle {
                        areaChip(localized(asksInChinese, zh: "就去「\(custom)」", en: "Use “\(custom)”")) {
                            area = custom
                            areaQuery = ""
                            areaFocused = false
                        }
                    }
                }
                if triedArea {
                    Text(localized(asksInChinese, zh: "先選擇地區", en: "Choose an area first"))
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(Theme.danger)
                }
            } else {
                Text(localized(asksInChinese, zh: "探索熱門景點", en: "Explore popular spots"))
                    .font(.system(size: 28, weight: .bold))
                    .foregroundStyle(Theme.textPrimary)
                    .padding(.top, 8)
                Text(localized(
                    asksInChinese,
                    zh: "圍繞「\(area)」，可以揀景點、活動或餐廳",
                    en: "Around \(area). Pick a place, event, or restaurant."
                ))
                .font(.subheadline)
                .foregroundStyle(Theme.textSecondary)
                .fixedSize(horizontal: false, vertical: true)

                if usingCitywideFallback {
                    Text(localized(
                        asksInChinese,
                        zh: "呢個地區未有專屬建議，先睇香港熱門。",
                        en: "No local picks yet. Here are popular Hong Kong spots."
                    ))
                    .font(.subheadline)
                    .foregroundStyle(Theme.textSecondary)
                }

                ForEach(Array(suggested.enumerated()), id: \.element.id) { index, spot in
                    spotRow(spot, rank: index + 1)
                }
            }
        }
    }

    private func spotRow(_ spot: PlanSpot, rank: Int) -> some View {
        let picked = pickedIDs.contains(spot.id)
        let name = spot.name(asksInChinese)
        return Button {
            toggle(spot.id)
        } label: {
            HStack(spacing: 12) {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(LinearGradient(
                        colors: [Color(hex: spot.startHex), Color(hex: spot.endHex)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    ))
                    .frame(width: 64, height: 64)
                    .overlay {
                        Image(systemName: spot.symbol)
                            .font(.title3.weight(.semibold))
                            .foregroundStyle(.white)
                    }
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Top \(rank)")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(Color(hex: 0x1F9D55))
                    Text(name)
                        .font(.body.weight(.semibold))
                        .foregroundStyle(Theme.textPrimary)
                        .multilineTextAlignment(.leading)
                    Text("\(spot.kind(asksInChinese)) · \(spot.duration(asksInChinese))")
                        .font(.subheadline)
                        .foregroundStyle(Theme.textSecondary)
                }
                Spacer(minLength: 8)
                Image(systemName: picked ? "checkmark" : "plus")
                    .font(.body.weight(.semibold))
                    .foregroundStyle(picked ? Theme.brand : Theme.textPrimary)
                    .frame(width: 44, height: 44)
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(name), \(spot.kind(asksInChinese)), \(spot.duration(asksInChinese))")
        .accessibilityAddTraits(picked ? .isSelected : [])
    }

    private var stepThree: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(localized(asksInChinese, zh: "還有要補充的嗎？", en: "Anything else to add?"))
                .font(.system(size: 28, weight: .bold))
                .foregroundStyle(Theme.textPrimary)

            HStack(spacing: 8) {
                Text(localized(asksInChinese, zh: "補充其他偏好", en: "Other notes"))
                    .font(.title3.bold())
                    .foregroundStyle(Theme.textPrimary)
                Text(localized(asksInChinese, zh: "選填", en: "Optional"))
                    .font(.subheadline)
                    .foregroundStyle(Theme.textSecondary)
            }
            .padding(.top, 4)

            TextField(
                localized(asksInChinese, zh: "適合長輩、我不想早起...", en: "Good for elders, no early starts..."),
                text: $note,
                axis: .vertical
            )
            .font(.body)
            .lineLimit(3...6)
            .padding(16)
            .frame(maxWidth: .infinity, minHeight: 96, alignment: .topLeading)
            .background(Theme.surface, in: RoundedRectangle(cornerRadius: 28, style: .continuous))
        }
    }

    private func choiceChip(title: String, symbol: String, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Image(systemName: symbol)
                    .font(.subheadline.weight(.semibold))
                Text(title)
                    .font(.subheadline.weight(.medium))
            }
            .foregroundStyle(selected ? Theme.brand : Theme.textPrimary)
            .padding(.horizontal, 14)
            .frame(minHeight: 44)
            .background(selected ? Theme.brandSubtle : Theme.surface, in: Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private func areaChip(_ title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.subheadline.weight(.medium))
                .foregroundStyle(Theme.textPrimary)
                .padding(.horizontal, 14)
                .frame(minHeight: 40)
                .background(Theme.surface, in: Capsule())
        }
        .buttonStyle(.plain)
    }

    private var bottomBar: some View {
        Button(action: primaryAction) {
            HStack(spacing: 8) {
                if generating {
                    ProgressView()
                        .tint(Theme.background)
                } else if showsSparkle {
                    Image(systemName: "sparkles")
                }
                Text(primaryTitle)
            }
            .font(.body.weight(.semibold))
            .foregroundStyle(Theme.background)
            .frame(maxWidth: .infinity)
            .frame(height: 56)
            .background(Theme.textPrimary, in: Capsule())
        }
        .buttonStyle(.plain)
        .disabled(generating)
        .padding(.horizontal, 24)
        .padding(.top, 8)
        .padding(.bottom, 6)
        .background(Theme.background)
        .accessibilityLabel(primaryTitle)
    }

    private var showsSparkle: Bool {
        (step == 2 && !area.isEmpty && pickedIDs.isEmpty) || step == 3
    }

    private var primaryTitle: String {
        switch step {
        case 1:
            localized(asksInChinese, zh: "下一步", en: "Next")
        case 2:
            area.isEmpty || !pickedIDs.isEmpty
                ? localized(asksInChinese, zh: "下一步", en: "Next")
                : localized(asksInChinese, zh: "跳過，給我驚喜", en: "Skip, surprise me")
        default:
            localized(asksInChinese, zh: "生成行程", en: "Create the plan")
        }
    }

    private var chatScreen: some View {
        VStack(spacing: 0) {
            chatHeader
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(alignment: .leading, spacing: 16) {
                        if let first = messages.first {
                            messageBody(first)
                            planCard
                            viewPlanButton
                            FlowChips(spacing: 8) {
                                ForEach(quickReplies) { reply in
                                    quickChip(reply)
                                }
                            }
                        }
                        ForEach(Array(messages.dropFirst())) { message in
                            messageBody(message)
                        }
                        Color.clear.frame(height: 1).id("bottom")
                    }
                    .padding(.horizontal, 20)
                    .padding(.top, 8)
                    .padding(.bottom, 12)
                }
                .onChange(of: messages.count) { _, _ in
                    if reduceMotion {
                        proxy.scrollTo("bottom", anchor: .bottom)
                    } else {
                        withAnimation { proxy.scrollTo("bottom", anchor: .bottom) }
                    }
                }
            }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            chatComposer
        }
        .confirmationDialog(
            localized(asksInChinese, zh: "行程", en: "Plan"),
            isPresented: $showMenu,
            titleVisibility: .visible
        ) {
            Button(localized(asksInChinese, zh: "重新規劃", en: "Plan again")) {
                showChat = false
                step = 1
            }
            Button(localized(asksInChinese, zh: "關閉", en: "Close")) { onClose() }
            Button(localized(asksInChinese, zh: "取消", en: "Cancel"), role: .cancel) {}
        }
        .confirmationDialog(
            localized(asksInChinese, zh: "加入內容", en: "Add"),
            isPresented: $showAttach,
            titleVisibility: .visible
        ) {
            Button(localized(asksInChinese, zh: "貼上示範連結", en: "Paste a sample link")) {
                draft = "https://www.discoverhongkong.com"
            }
            Button(localized(asksInChinese, zh: "取消", en: "Cancel"), role: .cancel) {}
        }
    }

    private var chatHeader: some View {
        HStack(spacing: 8) {
            Button { onClose() } label: {
                Image(systemName: "xmark")
                    .font(.body.weight(.semibold))
                    .foregroundStyle(Theme.textPrimary)
                    .frame(width: 44, height: 44)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(localized(asksInChinese, zh: "關閉", en: "Close"))

            Spacer(minLength: 4)

            Button { showDetail = true } label: {
                HStack(spacing: 4) {
                    Text(plan.title)
                        .font(.subheadline.weight(.semibold))
                        .lineLimit(1)
                    Image(systemName: "chevron.right")
                        .font(.caption.weight(.bold))
                }
                .foregroundStyle(Theme.textPrimary)
                .padding(.horizontal, 14)
                .frame(height: 36)
                .background(Theme.surface, in: Capsule())
                .overlay(Capsule().stroke(Theme.separator, lineWidth: 1))
            }
            .buttonStyle(.plain)
            .frame(maxWidth: 230)
            .accessibilityLabel(plan.title)
            .accessibilityHint(localized(asksInChinese, zh: "查看計畫", en: "View the plan"))

            Spacer(minLength: 4)

            Button { showMenu = true } label: {
                Image(systemName: "line.3.horizontal")
                    .font(.body.weight(.semibold))
                    .foregroundStyle(Theme.textPrimary)
                    .frame(width: 44, height: 44)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(localized(asksInChinese, zh: "更多", en: "More"))
        }
        .padding(.horizontal, 8)
    }

    private func messageBody(_ message: AIChatMessage) -> some View {
        HStack {
            if message.role == .user { Spacer(minLength: 48) }
            Text(message.text)
                .font(.body)
                .foregroundStyle(Theme.textPrimary)
                .lineSpacing(4)
                .multilineTextAlignment(.leading)
                .padding(.horizontal, message.role == .user ? 14 : 0)
                .padding(.vertical, message.role == .user ? 10 : 0)
                .background {
                    if message.role == .user {
                        RoundedRectangle(cornerRadius: 18, style: .continuous)
                            .fill(Theme.brandSubtle)
                    }
                }
            if message.role == .assistant { Spacer(minLength: 12) }
        }
        .frame(maxWidth: .infinity, alignment: message.role == .user ? .trailing : .leading)
    }

    private var planCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(plan.title)
                .font(.headline)
                .foregroundStyle(Theme.textPrimary)
            Text(plan.dateLine)
                .font(.subheadline)
                .foregroundStyle(Theme.textSecondary)
            Text(plan.dayLine)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(Theme.textPrimary)
            Text(plan.route)
                .font(.subheadline)
                .foregroundStyle(Theme.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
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

    private var viewPlanButton: some View {
        Button { showDetail = true } label: {
            HStack(spacing: 6) {
                Image(systemName: "arrow.up.forward")
                Text(localized(asksInChinese, zh: "查看計畫", en: "View plan"))
            }
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(Theme.textPrimary)
            .padding(.horizontal, 16)
            .frame(height: 40)
            .background(Theme.surface, in: Capsule())
            .overlay(Capsule().stroke(Theme.separator, lineWidth: 1))
        }
        .buttonStyle(.plain)
    }

    private func quickChip(_ reply: ChatAction) -> some View {
        Button { send(reply.title) } label: {
            HStack(spacing: 6) {
                Image(systemName: reply.icon)
                    .foregroundStyle(reply.tint)
                Text(reply.title)
                    .foregroundStyle(Theme.textPrimary)
            }
            .font(.subheadline)
            .padding(.horizontal, 12)
            .frame(minHeight: 40)
            .background(Theme.surface, in: Capsule())
            .overlay(Capsule().stroke(Theme.separator, lineWidth: 1))
        }
        .buttonStyle(.plain)
    }

    private var chatComposer: some View {
        VStack(spacing: 8) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(tools) { tool in
                        Button { useTool(tool.id) } label: {
                            HStack(spacing: 4) {
                                if tool.usesAIMark {
                                    AIMark(size: 13)
                                } else {
                                    Image(systemName: tool.icon)
                                        .font(.caption.weight(.semibold))
                                }
                                Text(tool.title)
                                    .font(.caption.weight(.medium))
                            }
                            .foregroundStyle(Theme.textPrimary)
                            .padding(.horizontal, 10)
                            .frame(height: 32)
                            .background(Theme.surface, in: Capsule())
                            .overlay(Capsule().stroke(Theme.separator, lineWidth: 1))
                        }
                        .buttonStyle(.plain)
                    }
                }
            }

            HStack(alignment: .bottom, spacing: 4) {
                Button { showAttach = true } label: {
                    Image(systemName: "plus")
                        .font(.body.weight(.medium))
                        .foregroundStyle(Theme.textPrimary)
                        .frame(width: 44, height: 44)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(localized(asksInChinese, zh: "加入內容", en: "Add"))

                TextField(
                    localized(asksInChinese, zh: "輸入訊息或貼上連結", en: "Message or paste a link"),
                    text: $draft,
                    axis: .vertical
                )
                .font(.body)
                .lineLimit(1...4)
                .focused($composerFocused)
                .padding(.vertical, 10)

                if draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    Button {
                        draft = localized(asksInChinese, zh: "我想少走一點，餐廳要近。", en: "Less walking, and a nearby restaurant.")
                    } label: {
                        Image(systemName: "mic")
                            .font(.body.weight(.medium))
                            .foregroundStyle(Theme.textPrimary)
                            .frame(width: 44, height: 44)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(localized(asksInChinese, zh: "填入示範語音", en: "Insert a sample voice line"))
                } else {
                    Button(action: { send(nil) }) {
                        Image(systemName: "arrow.up")
                            .font(.body.weight(.bold))
                            .foregroundStyle(.white)
                            .frame(width: 36, height: 36)
                            .background(Theme.brand, in: Circle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(localized(asksInChinese, zh: "送出", en: "Send"))
                }
            }
            .padding(.leading, 4)
            .padding(.trailing, 6)
            .background(Theme.surface, in: Capsule())
            .overlay(Capsule().stroke(Theme.separator, lineWidth: 1))

            Text(localized(asksInChinese, zh: "示範回覆 · 尚未連接 AI", en: "Sample reply · AI isn't connected"))
                .font(.caption2)
                .foregroundStyle(Theme.textSecondary)
                .frame(maxWidth: .infinity)
        }
        .padding(.horizontal, 16)
        .padding(.top, 8)
        .padding(.bottom, 4)
        .background(Theme.background)
    }

    private var visibleAreas: [PlanArea] {
        let query = areaQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        if query.isEmpty { return Array(PlanArea.all.prefix(6)) }
        return Array(PlanArea.all.filter { $0.matches(query) }.prefix(6))
    }

    private var customAreaTitle: String? {
        let query = areaQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return nil }
        let exact = PlanArea.all.contains { $0.title(asksInChinese).caseInsensitiveCompare(query) == .orderedSame }
        return exact ? nil : query
    }

    private var hasSchedule: Bool {
        startDay != nil
    }

    private var dateFieldTitle: String {
        guard let start = startDay else {
            return localized(asksInChinese, zh: "選擇日期", en: "Choose a date")
        }
        return monthDay(start)
    }

    private var selectedHolidayName: String? {
        guard let start = startDay else { return nil }
        return holidays[holidayKey(start)]
    }

    private var timeOrderValid: Bool {
        clockMinutes(startTime) < clockMinutes(endTime)
    }

    private var stepOneHint: String? {
        guard triedContinue else { return nil }
        if companion == nil || purpose == nil {
            return localized(asksInChinese, zh: "請選擇同行同目的", en: "Choose who you're with and the purpose")
        }
        if !hasSchedule {
            return localized(asksInChinese, zh: "請選擇日期", en: "Choose a date")
        }
        if !timeOrderValid {
            return localized(asksInChinese, zh: "結束時間要遲過開始時間", en: "End time has to be after the start")
        }
        return nil
    }

    private var suggested: [PlanSpot] {
        PlanSpot.suggested(for: area)
    }

    private var usingCitywideFallback: Bool {
        !PlanSpot.citywide(area) && !PlanSpot.catalog.contains { $0.matches(area) }
    }

    private var quickReplies: [ChatAction] {
        [
            ChatAction(id: "depart", icon: "mappin.circle.fill", tint: Color(hex: 0xE24B4B), title: localized(asksInChinese, zh: "確認由\(plan.area)出發", en: "Leave from \(plan.area)")),
            ChatAction(id: "time", icon: "clock.fill", tint: Theme.brand, title: localized(asksInChinese, zh: "我想準時\(plan.endClock)結束", en: "End at \(plan.endClock)")),
            ChatAction(id: "food", icon: "fork.knife.circle.fill", tint: Color(hex: 0x1F9D55), title: localized(asksInChinese, zh: "幫我再加一間餐廳", en: "Add another restaurant")),
        ]
    }

    private var tools: [ChatAction] {
        [
            ChatAction(id: "route", icon: "point.topleft.down.to.point.bottomright.curvepath", tint: Theme.textPrimary, title: localized(asksInChinese, zh: "路線優化", en: "Reorder route")),
            ChatAction(id: "link", icon: "link", tint: Theme.textPrimary, title: localized(asksInChinese, zh: "連結解析", en: "Read a link")),
            ChatAction(id: "judge", icon: "checklist", tint: Theme.textPrimary, title: localized(asksInChinese, zh: "行程判官", en: "Review plan")),
            ChatAction(id: "ai", icon: "sparkles", tint: Theme.brand, title: "AI", usesAIMark: true),
        ]
    }

    private func selectArea(_ item: PlanArea) {
        area = item.title(asksInChinese)
        areaQuery = ""
        areaFocused = false
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
    }

    private func commitTypedArea() {
        let typed = areaQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        if area.isEmpty, !typed.isEmpty {
            area = typed
            areaQuery = ""
        }
    }

    private func toggle(_ id: String) {
        if let index = pickedIDs.firstIndex(of: id) {
            pickedIDs.remove(at: index)
        } else {
            pickedIDs.append(id)
        }
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
    }

    private func primaryAction() {
        switch step {
        case 1:
            continueStepOne()
        case 2:
            continueStepTwo()
        default:
            generate()
        }
    }

    private func continueStepOne() {
        guard companion != nil, purpose != nil, hasSchedule, timeOrderValid else {
            triedContinue = true
            UIImpactFeedbackGenerator(style: .rigid).impactOccurred()
            return
        }
        advance(to: 2)
    }

    private func continueStepTwo() {
        commitTypedArea()
        guard !area.isEmpty else {
            triedArea = true
            UIImpactFeedbackGenerator(style: .rigid).impactOccurred()
            return
        }
        advance(to: 3)
    }

    private func advance(to next: Int) {
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.2)) {
            step = next
        }
    }

    private func back() {
        if step == 1 {
            onClose()
            return
        }
        withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.2)) {
            step -= 1
        }
    }

    private func generate() {
        guard companion != nil, purpose != nil, hasSchedule, timeOrderValid, !area.isEmpty else {
            UIImpactFeedbackGenerator(style: .rigid).impactOccurred()
            return
        }
        generating = true
        generation += 1
        let token = generation
        let delay: Duration = reduceMotion ? .milliseconds(1) : .milliseconds(650)
        Task { @MainActor in
            try? await Task.sleep(for: delay)
            guard token == generation else { return }
            plan = makeCard()
            messages = [AIChatMessage(role: .assistant, text: openingText())]
            generating = false
            withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.2)) {
                showChat = true
            }
        }
    }

    private func makeCard() -> AIPlanCard {
        let names = pickedSpots().map { $0.name(asksInChinese) }
        let days = dayCount()
        let chosenPurpose = purpose ?? .explore
        let chosenCompanion = companion ?? .friend
        return AIPlanCard(
            title: planTitle(days: days, purpose: chosenPurpose),
            dateLine: dateLine(),
            dayLine: dayLine(purpose: chosenPurpose),
            stops: names,
            companion: chosenCompanion.title(asksInChinese),
            purpose: chosenPurpose.title(asksInChinese),
            note: note.trimmingCharacters(in: .whitespacesAndNewlines),
            area: area,
            timeLine: "\(clockText(startTime))–\(clockText(endTime))",
            endClock: clockText(endTime)
        )
    }

    private func pickedSpots() -> [PlanSpot] {
        let pool = suggested
        let chosen = pickedIDs.compactMap { id in
            pool.first { $0.id == id } ?? PlanSpot.catalog.first { $0.id == id }
        }
        if !chosen.isEmpty { return chosen }
        return Array(pool.prefix(4))
    }

    private func openingText() -> String {
        var lines: [String] = []
        if asksInChinese {
            lines.append("我按你揀的範圍排咗一個示範行程，而家未連接 AI。出發前想確認三件事：")
            lines.append("")
            lines.append("1. 集合地點：你會由\(plan.area)出發，定係其他地方？")
            lines.append("2. 回程時間：行程大約到\(plan.endClock)結束。你想準時返，定係加碼去附近？")
            lines.append("3. 同行同目的：今次係\(plan.companion)，目的是\(plan.purpose)。有冇飲食限制要避開？")
            if !plan.note.isEmpty {
                lines.append("你補充咗：\(plan.note)")
            }
            lines.append("")
            lines.append("你想先調整哪一項？")
        } else {
            lines.append("I drafted a sample plan from your choices. A live model isn't connected yet. Three things to confirm:")
            lines.append("")
            lines.append("1. Meeting point: are you leaving from \(plan.area), or somewhere else?")
            lines.append("2. Return time: this wraps up around \(plan.endClock). End on time, or add a stop nearby?")
            lines.append("3. Company and purpose: \(plan.companion), for \(plan.purpose). Any food limits to avoid?")
            if !plan.note.isEmpty {
                lines.append("You added: \(plan.note)")
            }
            lines.append("")
            lines.append("Which one should we adjust first?")
        }
        return lines.joined(separator: "\n")
    }

    private func send(_ text: String?) {
        let value = (text ?? draft).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !value.isEmpty else { return }
        draft = ""
        messages.append(AIChatMessage(role: .user, text: value))
        apply(value)
        messages.append(AIChatMessage(role: .assistant, text: mockAnswer(value)))
    }

    private func apply(_ text: String) {
        let lower = text.lowercased()
        if text.contains("餐廳") || lower.contains("restaurant") {
            let names = Set(plan.stops)
            let pool = PlanSpot.catalog.filter { $0.isRestaurant && !names.contains($0.name(asksInChinese)) }
            if let pick = pool.first(where: { $0.matches(plan.area) }) ?? pool.first {
                plan.stops.append(pick.name(asksInChinese))
            }
        }
        if text.contains("少走") || lower.contains("walk") {
            if plan.stops.count > 2 {
                plan.stops = Array(plan.stops.prefix(2))
            }
        }
    }

    private func mockAnswer(_ text: String) -> String {
        let lower = text.lowercased()
        if lower.contains("http") {
            return localized(asksInChinese, zh: "我睇到這個連結。連接 AI 之後先可以讀內容，而家保持示範行程。", en: "I can see the link. Reading it needs a live model, so the sample plan stays.")
        }
        if text.contains("出發") || lower.contains("leave") {
            return localized(asksInChinese, zh: "好，集合地點就定在\(plan.area)。第一站會放近出發點。", en: "We'll meet in \(plan.area) and start nearby.")
        }
        if text.contains("準時") || text.contains("結束") || lower.contains("end at") {
            return localized(asksInChinese, zh: "明白，行程會在\(plan.endClock)前收工，不加夜景。", en: "Understood. We'll finish by \(plan.endClock) and skip a night add-on.")
        }
        if text.contains("餐廳") || lower.contains("restaurant") {
            return localized(asksInChinese, zh: "加咗一間餐廳。而家路線係：\(plan.route)", en: "Added a restaurant. The route is now: \(plan.route)")
        }
        if text.contains("少走") || lower.contains("walk") {
            return localized(asksInChinese, zh: "我收短咗路線，保留最近的兩站：\(plan.route)", en: "I shortened the walk and kept two stops: \(plan.route)")
        }
        return localized(asksInChinese, zh: "收到。我先按你講的調整示範行程。正式 AI 尚未連接。", en: "Noted. I adjusted the sample plan. A live model isn't connected yet.")
    }

    private func useTool(_ id: String) {
        switch id {
        case "route":
            guard plan.stops.count > 1 else {
                messages.append(AIChatMessage(role: .assistant, text: localized(asksInChinese, zh: "景點太少，未需要改路線。", en: "There aren't enough stops to reorder.")))
                return
            }
            plan.stops.reverse()
            messages.append(AIChatMessage(role: .assistant, text: localized(asksInChinese, zh: "我將景點改成順路順序：\(plan.route)", en: "I reordered the stops: \(plan.route)")))
        case "link":
            draft = "https://www.discoverhongkong.com"
            messages.append(AIChatMessage(role: .assistant, text: localized(asksInChinese, zh: "貼上連結後我可以讀內容。而家未連接 AI，先保留示範行程。", en: "Paste a link and I can read it once AI is connected. The sample plan stays for now.")))
        case "judge":
            messages.append(AIChatMessage(role: .assistant, text: judgeText()))
        case "ai":
            composerFocused = true
        default:
            break
        }
    }

    private func judgeText() -> String {
        if plan.stops.count >= 5 {
            return localized(
                asksInChinese,
                zh: "行程有點密。\(plan.stops.count) 個站放在\(plan.timeLine)裡面會趕。建議減到 3 個，留時間食飯。",
                en: "This is tight. \(plan.stops.count) stops inside \(plan.timeLine) will feel rushed. Keep 3 and leave time to eat."
            )
        }
        return localized(
            asksInChinese,
            zh: "節奏可以。\(plan.companion)去\(plan.area)，目的是\(plan.purpose)。記住留返程時間。",
            en: "The pace works. \(plan.companion) in \(plan.area), for \(plan.purpose). Leave time to head back."
        )
    }

    private func planTitle(days: Int, purpose: OutingPurpose) -> String {
        if asksInChinese {
            let span = days <= 1 ? "一日遊" : "\(days)日遊"
            return "\(area)\(purpose.compactZh)\(span)"
        }
        if days <= 1 { return "\(purpose.compactEn) day in \(area)" }
        return "\(purpose.compactEn) · \(days) days in \(area)"
    }

    private func dateLine() -> String {
        let time = "\(clockText(startTime))–\(clockText(endTime))"
        guard let start = startDay else { return time }
        return "\(monthDay(start)) · \(time)"
    }

    private func dayLine(purpose: OutingPurpose) -> String {
        let theme = asksInChinese ? "\(area)\(purpose.compactZh)" : "\(purpose.compactEn) in \(area)"
        guard let start = startDay else { return theme }
        let stamp = formatted(start, pattern: asksInChinese ? "MM.dd EEE" : "MMM d, EEE")
        return "\(stamp) \(theme)"
    }

    private func dayCount() -> Int {
        1
    }

    private func monthDay(_ date: Date) -> String {
        formatted(date, pattern: asksInChinese ? "M月d日" : "MMM d")
    }

    private func clockText(_ date: Date) -> String {
        formatted(date, pattern: "HH:mm")
    }

    private func clockMinutes(_ date: Date) -> Int {
        let parts = hongKongCalendar().dateComponents([.hour, .minute], from: date)
        return (parts.hour ?? 0) * 60 + (parts.minute ?? 0)
    }

    private func timeField(_ title: String, selection: Binding<Date>) -> some View {
        HStack(spacing: 8) {
            Text(title)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(Theme.textSecondary)
            DatePicker(title, selection: selection, displayedComponents: .hourAndMinute)
                .labelsHidden()
                .datePickerStyle(.compact)
                .tint(Theme.brand)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 16)
        .frame(maxWidth: .infinity, minHeight: 56, alignment: .leading)
        .background(Theme.surface, in: Capsule())
        .accessibilityElement(children: .combine)
    }

    private func formatted(_ date: Date, pattern: String) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: asksInChinese ? "zh_Hant_HK" : "en_HK")
        formatter.timeZone = TimeZone(identifier: "Asia/Hong_Kong")
        formatter.dateFormat = pattern
        return formatter.string(from: date)
    }

    static func clock(hour: Int, minute: Int) -> Date {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Asia/Hong_Kong") ?? .current
        return calendar.date(from: DateComponents(hour: hour, minute: minute)) ?? Date()
    }
}

private struct CapsuleField: ViewModifier {
    func body(content: Content) -> some View {
        content
            .padding(.horizontal, 16)
            .frame(maxWidth: .infinity, minHeight: 56, alignment: .leading)
            .background(Theme.surface, in: Capsule())
    }
}

private struct DateTimeSheet: View {
    @Binding var startDay: Date?
    var holidays: [String: String]
    var asksInChinese: Bool
    var onConfirm: () -> Void

    @State private var draftStart: Date?
    @State private var shownHolidays: [String: String]
    @State private var error = ""

    init(
        startDay: Binding<Date?>,
        holidays: [String: String],
        asksInChinese: Bool,
        onConfirm: @escaping () -> Void
    ) {
        _startDay = startDay
        self.holidays = holidays
        self.asksInChinese = asksInChinese
        self.onConfirm = onConfirm
        _draftStart = State(initialValue: startDay.wrappedValue)
        _shownHolidays = State(initialValue: holidays)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(localized(asksInChinese, zh: "你想去多久？", en: "How long?"))
                .font(.system(size: 28, weight: .bold))
                .foregroundStyle(Theme.textPrimary)

            ScrollViewReader { proxy in
                ScrollView {
                    VStack(alignment: .leading, spacing: 28) {
                        ForEach(0..<14, id: \.self) { offset in
                            if let month = monthDate(offset: offset) {
                                monthSection(month)
                                    .id(monthID(month))
                            }
                        }
                    }
                    .padding(.bottom, 24)
                }
                .onAppear {
                    var transaction = Transaction()
                    transaction.disablesAnimations = true
                    withTransaction(transaction) {
                        proxy.scrollTo(monthID(draftStart ?? Date()), anchor: .top)
                    }
                }
            }
        }
        .padding(.horizontal, 20)
        .padding(.top, 12)
        .background(Theme.surface.ignoresSafeArea())
        .safeAreaInset(edge: .bottom, spacing: 0) {
            confirmBar
        }
        .task(id: asksInChinese) {
            if !holidays.isEmpty {
                shownHolidays = holidays
            }
            let loaded = await HKPublicHolidayCalendar.shared.holidays(chinese: asksInChinese)
            if !loaded.isEmpty {
                shownHolidays = loaded
            }
        }
    }

    private var weekdayHeader: some View {
        LazyVGrid(columns: columns, spacing: 0) {
            ForEach(weekdaySymbols, id: \.self) { symbol in
                Text(symbol)
                    .font(.caption.weight(.medium))
                    .foregroundStyle(Theme.textSecondary)
                    .frame(maxWidth: .infinity)
            }
        }
    }

    private var confirmBar: some View {
        VStack(spacing: 8) {
            if !error.isEmpty {
                Text(error)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Theme.danger)
                    .multilineTextAlignment(.center)
                    .lineLimit(2)
            } else if let name = selectedHolidayName {
                Text(name)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Color(hex: 0xFF3B30))
                    .multilineTextAlignment(.center)
                    .lineLimit(2)
            }
            Button(action: confirm) {
                Text(localized(asksInChinese, zh: "確定", en: "Done"))
                    .font(.body.weight(.semibold))
                    .foregroundStyle(Theme.background)
                    .frame(width: 168, height: 52)
                    .background(Theme.textPrimary, in: Capsule())
            }
            .buttonStyle(.plain)
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 12)
        .padding(.bottom, 8)
        .background {
            LinearGradient(
                colors: [Theme.surface.opacity(0), Theme.surface],
                startPoint: .top,
                endPoint: .center
            )
        }
    }

    private var columns: [GridItem] {
        Array(repeating: GridItem(.flexible(), spacing: 0), count: 7)
    }

    private var weekdaySymbols: [String] {
        asksInChinese
            ? ["週一", "週二", "週三", "週四", "週五", "週六", "週日"]
            : ["Mon", "Tue", "Wed", "Thu", "Fri", "Sat", "Sun"]
    }

    private var selectedHolidayName: String? {
        guard let start = draftStart else { return nil }
        return shownHolidays[holidayKey(start)]
    }

    private func monthSection(_ month: Date) -> some View {
        let calendar = hongKongCalendar()
        let cells = monthCells(for: month, calendar: calendar)
        return VStack(alignment: .leading, spacing: 10) {
            Text(monthTitle(month))
                .font(.system(size: 28, weight: .bold))
                .foregroundStyle(Theme.textPrimary)
            weekdayHeader
            LazyVGrid(columns: columns, spacing: 6) {
                ForEach(Array(cells.enumerated()), id: \.offset) { _, cell in
                    if let cell {
                        dayButton(cell, calendar: calendar)
                    } else {
                        Color.clear.frame(height: 48)
                    }
                }
            }
        }
    }

    private func dayButton(_ date: Date, calendar: Calendar) -> some View {
        let selected = role(for: date, calendar: calendar) == .single
        let holiday = shownHolidays[holidayKey(date, calendar: calendar)]
        return Button {
            select(date, calendar: calendar)
        } label: {
            VStack(spacing: 0) {
                Text("\(calendar.component(.day, from: date))")
                    .font(.body.weight(.semibold))
                    .foregroundStyle(selected ? Color(hex: 0x2498B4) : Theme.textPrimary)
                Text(holiday == nil ? " " : localized(asksInChinese, zh: "假", en: "Hol"))
                    .font(.system(size: 9, weight: .semibold))
                    .foregroundStyle(holiday == nil ? Color.clear : Color(hex: 0xFF3B30))
            }
            .frame(maxWidth: .infinity)
            .frame(height: 48)
            .background {
                if selected {
                    Circle()
                        .fill(Color(hex: 0xD4F1FA))
                        .frame(width: 42, height: 42)
                }
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(accessibilityDay(date, holiday: holiday))
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private func select(_ date: Date, calendar: Calendar) {
        error = ""
        draftStart = calendar.startOfDay(for: date)
        UIImpactFeedbackGenerator(style: .soft).impactOccurred()
    }

    private func role(for date: Date, calendar: Calendar) -> DayRole {
        guard let start = draftStart else { return .none }
        let day = calendar.startOfDay(for: date)
        return calendar.isDate(day, inSameDayAs: calendar.startOfDay(for: start)) ? .single : .none
    }

    private func confirm() {
        guard let start = draftStart else {
            error = localized(asksInChinese, zh: "請選擇一日", en: "Choose one day")
            return
        }
        startDay = hongKongCalendar().startOfDay(for: start)
        error = ""
        onConfirm()
    }

    private func monthDate(offset: Int) -> Date? {
        let calendar = hongKongCalendar()
        return calendar.date(byAdding: .month, value: offset, to: firstMonth(calendar))
    }

    private func firstMonth(_ calendar: Calendar) -> Date {
        let today = startOfMonth(Date(), calendar: calendar)
        guard let picked = draftStart else { return today }
        return min(today, startOfMonth(picked, calendar: calendar))
    }

    private func startOfMonth(_ date: Date, calendar: Calendar) -> Date {
        let parts = calendar.dateComponents([.year, .month], from: date)
        return calendar.date(from: parts) ?? date
    }

    private func monthID(_ date: Date) -> String {
        let parts = hongKongCalendar().dateComponents([.year, .month], from: date)
        return "\(parts.year ?? 0)-\(parts.month ?? 0)"
    }

    private func monthTitle(_ date: Date) -> String {
        date.formatted(
            Date.FormatStyle()
                .year()
                .month(.wide)
                .locale(Locale(identifier: asksInChinese ? "zh_Hant_HK" : "en_HK"))
        )
    }

    private func monthCells(for month: Date, calendar: Calendar) -> [Date?] {
        guard let interval = calendar.dateInterval(of: .month, for: month) else { return [] }
        let start = interval.start
        let weekday = calendar.component(.weekday, from: start)
        let offset = (weekday + 5) % 7
        guard let range = calendar.range(of: .day, in: .month, for: start) else { return [] }
        var cells: [Date?] = Array(repeating: nil, count: offset)
        for day in range {
            cells.append(calendar.date(byAdding: .day, value: day - 1, to: start))
        }
        return cells
    }

    private func accessibilityDay(_ date: Date, holiday: String?) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: asksInChinese ? "zh_Hant_HK" : "en_HK")
        formatter.timeZone = TimeZone(identifier: "Asia/Hong_Kong")
        formatter.dateStyle = .long
        var text = formatter.string(from: date)
        if let holiday {
            text += localized(asksInChinese, zh: "，公眾假期，\(holiday)", en: ", public holiday, \(holiday)")
        }
        return text
    }
}

private enum DayRole {
    case none, single
}

private struct PlanDetailSheet: View {
    var plan: AIPlanCard
    var asksInChinese: Bool
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    Text(plan.dateLine)
                        .font(.subheadline)
                        .foregroundStyle(Theme.textSecondary)
                    Text("\(plan.companion) · \(plan.purpose)")
                        .font(.body.weight(.semibold))
                        .foregroundStyle(Theme.textPrimary)
                    if !plan.note.isEmpty {
                        Text(plan.note)
                            .font(.body)
                            .foregroundStyle(Theme.textPrimary)
                    }
                    ForEach(Array(plan.stops.enumerated()), id: \.offset) { index, stop in
                        HStack(spacing: 12) {
                            Text("\(index + 1)")
                                .font(.subheadline.weight(.bold))
                                .foregroundStyle(Theme.brand)
                                .frame(width: 32, height: 32)
                                .background(Theme.brandSubtle, in: Circle())
                            Text(stop)
                                .font(.body.weight(.semibold))
                                .foregroundStyle(Theme.textPrimary)
                        }
                    }
                    Text(localized(asksInChinese, zh: "示範行程，尚未連接 AI", en: "Sample plan. AI isn't connected yet."))
                        .font(.caption)
                        .foregroundStyle(Theme.textSecondary)
                }
                .padding(20)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .background(Theme.background)
            .navigationTitle(plan.title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button(localized(asksInChinese, zh: "完成", en: "Done")) { dismiss() }
                }
            }
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
    }
}

private struct AIPlanCard {
    var title: String
    var dateLine: String
    var dayLine: String
    var stops: [String]
    var companion: String
    var purpose: String
    var note: String
    var area: String
    var timeLine: String
    var endClock: String

    var route: String { stops.joined(separator: " → ") }

    static let empty = AIPlanCard(
        title: "",
        dateLine: "",
        dayLine: "",
        stops: [],
        companion: "",
        purpose: "",
        note: "",
        area: "",
        timeLine: "",
        endClock: ""
    )
}

private struct AIChatMessage: Identifiable {
    enum Role { case assistant, user }
    let id = UUID()
    var role: Role
    var text: String
}

private struct ChatAction: Identifiable {
    let id: String
    let icon: String
    let tint: Color
    let title: String
    var usesAIMark = false
}

private enum Companion: String, CaseIterable, Identifiable {
    case friend, couple, family, alone

    var id: String { rawValue }

    var symbol: String {
        switch self {
        case .friend: "person.2.fill"
        case .couple: "heart.fill"
        case .family: "person.3.fill"
        case .alone: "person.fill"
        }
    }

    func title(_ chinese: Bool) -> String {
        switch self {
        case .friend: localized(chinese, zh: "朋友", en: "Friend")
        case .couple: localized(chinese, zh: "情侶", en: "Couple")
        case .family: localized(chinese, zh: "家人", en: "Family")
        case .alone: localized(chinese, zh: "一個人", en: "Alone")
        }
    }
}

private enum OutingPurpose: String, CaseIterable, Identifiable {
    case firstDate, anniversary, birthday, dating, explore

    var id: String { rawValue }

    var symbol: String {
        switch self {
        case .firstDate: "sparkles"
        case .anniversary: "gift.fill"
        case .birthday: "birthday.cake.fill"
        case .dating: "heart.fill"
        case .explore: "map.fill"
        }
    }

    func title(_ chinese: Bool) -> String {
        switch self {
        case .firstDate: localized(chinese, zh: "第一次約會", en: "First date")
        case .anniversary: localized(chinese, zh: "周年紀念", en: "Anniversary")
        case .birthday: localized(chinese, zh: "生日", en: "Birthday")
        case .dating: localized(chinese, zh: "約會", en: "Dating")
        case .explore: localized(chinese, zh: "探索", en: "Explore")
        }
    }

    var compactZh: String {
        switch self {
        case .firstDate: "初次約會"
        case .anniversary: "周年紀念"
        case .birthday: "生日"
        case .dating: "約會"
        case .explore: "探索"
        }
    }

    var compactEn: String {
        switch self {
        case .firstDate: "First date"
        case .anniversary: "Anniversary"
        case .birthday: "Birthday"
        case .dating: "Date"
        case .explore: "Explore"
        }
    }
}

private struct PlanArea: Identifiable {
    let zh: String
    let en: String
    var id: String { zh }

    func title(_ chinese: Bool) -> String { chinese ? zh : en }

    func matches(_ query: String) -> Bool {
        zh.contains(query) || en.localizedCaseInsensitiveContains(query)
    }

    static let all: [PlanArea] = [
        PlanArea(zh: "香港特別行政區", en: "Hong Kong"),
        PlanArea(zh: "中環", en: "Central"),
        PlanArea(zh: "尖沙咀", en: "Tsim Sha Tsui"),
        PlanArea(zh: "銅鑼灣", en: "Causeway Bay"),
        PlanArea(zh: "旺角", en: "Mong Kok"),
        PlanArea(zh: "西九龍", en: "West Kowloon"),
        PlanArea(zh: "上環", en: "Sheung Wan"),
        PlanArea(zh: "灣仔", en: "Wan Chai"),
        PlanArea(zh: "山頂", en: "Victoria Peak"),
        PlanArea(zh: "油麻地", en: "Yau Ma Tei"),
        PlanArea(zh: "佐敦", en: "Jordan"),
        PlanArea(zh: "黃大仙", en: "Wong Tai Sin"),
        PlanArea(zh: "赤柱", en: "Stanley"),
        PlanArea(zh: "西貢", en: "Sai Kung"),
        PlanArea(zh: "沙田", en: "Sha Tin"),
        PlanArea(zh: "東涌", en: "Tung Chung"),
        PlanArea(zh: "維多利亞港", en: "Victoria Harbour"),
        PlanArea(zh: "香港仔", en: "Aberdeen"),
        PlanArea(zh: "大嶼山", en: "Lantau"),
    ]
}

private struct PlanSpot: Identifiable {
    let id: String
    let nameZh: String
    let nameEn: String
    let kindZh: String
    let kindEn: String
    let durationZh: String
    let durationEn: String
    let symbol: String
    let startHex: UInt32
    let endHex: UInt32
    let areas: [String]
    let priority: Int

    func name(_ chinese: Bool) -> String { chinese ? nameZh : nameEn }
    func kind(_ chinese: Bool) -> String { chinese ? kindZh : kindEn }
    func duration(_ chinese: Bool) -> String { chinese ? durationZh : durationEn }
    var isRestaurant: Bool { kindZh == "餐廳" }

    func matches(_ area: String) -> Bool {
        let key = area.lowercased()
        return areas.contains { token in
            let needle = token.lowercased()
            return key == needle || key.contains(needle)
        }
    }

    static func citywide(_ area: String) -> Bool {
        let key = area.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return key == "香港" || key == "香港特別行政區" || key == "hong kong" || key == "hk"
    }

    static func suggested(for area: String) -> [PlanSpot] {
        let flagshipIDs = ["harbour", "peak", "disney", "ocean", "buddha", "wongtaisin"]
        let flagship = flagshipIDs.compactMap { id in catalog.first { $0.id == id } }
        if citywide(area) { return flagship }
        let matched = catalog
            .filter { $0.matches(area) }
            .sorted { lhs, rhs in
                if lhs.priority != rhs.priority { return lhs.priority < rhs.priority }
                return lhs.nameEn < rhs.nameEn
            }
        var result = Array(matched.prefix(6))
        if result.count < 6 {
            for spot in flagship where !result.contains(where: { $0.id == spot.id }) && result.count < 6 {
                result.append(spot)
            }
        }
        return result
    }

    static let catalog: [PlanSpot] = [
        PlanSpot(id: "harbour", nameZh: "維多利亞港", nameEn: "Victoria Harbour", kindZh: "觀光", kindEn: "Sightseeing", durationZh: "1–2小時", durationEn: "1–2 hr", symbol: "water.waves", startHex: 0x1A5CFF, endHex: 0x7EC8FF, areas: ["維多利亞港", "尖沙咀", "中環", "西九龍", "Victoria Harbour", "Tsim Sha Tsui", "Central", "West Kowloon"], priority: 1),
        PlanSpot(id: "peak", nameZh: "太平山", nameEn: "Victoria Peak", kindZh: "觀光", kindEn: "Sightseeing", durationZh: "2–3小時", durationEn: "2–3 hr", symbol: "mountain.2.fill", startHex: 0x0E7490, endHex: 0x5EEAD4, areas: ["山頂", "Victoria Peak", "The Peak"], priority: 2),
        PlanSpot(id: "disney", nameZh: "香港迪士尼樂園", nameEn: "Hong Kong Disneyland", kindZh: "玩樂", kindEn: "Play", durationZh: "1天", durationEn: "1 day", symbol: "sparkles", startHex: 0x7C3AED, endHex: 0xF0ABFC, areas: ["迪士尼", "大嶼山", "Disneyland", "Lantau"], priority: 2),
        PlanSpot(id: "ocean", nameZh: "海洋公園", nameEn: "Ocean Park", kindZh: "其他", kindEn: "Other", durationZh: "1天", durationEn: "1 day", symbol: "fish.fill", startHex: 0x0369A1, endHex: 0x38BDF8, areas: ["海洋公園", "香港仔", "Ocean Park", "Aberdeen"], priority: 2),
        PlanSpot(id: "buddha", nameZh: "天壇大佛", nameEn: "Tian Tan Buddha", kindZh: "觀光", kindEn: "Sightseeing", durationZh: "半天–1天", durationEn: "Half day–1 day", symbol: "building.columns.fill", startHex: 0xB45309, endHex: 0xFCD34D, areas: ["東涌", "大嶼山", "昂坪", "Tung Chung", "Ngong Ping", "Lantau"], priority: 2),
        PlanSpot(id: "wongtaisin", nameZh: "黃大仙祠", nameEn: "Wong Tai Sin Temple", kindZh: "觀光", kindEn: "Sightseeing", durationZh: "1–2小時", durationEn: "1–2 hr", symbol: "building.2.fill", startHex: 0xBE123C, endHex: 0xFDA4AF, areas: ["黃大仙", "Wong Tai Sin"], priority: 2),
        PlanSpot(id: "museum", nameZh: "香港藝術館", nameEn: "Hong Kong Museum of Art", kindZh: "觀光", kindEn: "Sightseeing", durationZh: "1–2小時", durationEn: "1–2 hr", symbol: "paintpalette.fill", startHex: 0x1D4ED8, endHex: 0x93C5FD, areas: ["尖沙咀", "西九龍", "Tsim Sha Tsui", "West Kowloon"], priority: 3),
        PlanSpot(id: "stars", nameZh: "星光大道", nameEn: "Avenue of Stars", kindZh: "觀光", kindEn: "Sightseeing", durationZh: "1小時", durationEn: "1 hr", symbol: "star.fill", startHex: 0xB45309, endHex: 0xFDE68A, areas: ["尖沙咀", "Tsim Sha Tsui"], priority: 3),
        PlanSpot(id: "taikwun", nameZh: "大館", nameEn: "Tai Kwun", kindZh: "觀光", kindEn: "Sightseeing", durationZh: "2小時", durationEn: "2 hr", symbol: "building.columns.fill", startHex: 0x44403C, endHex: 0xD6D3D1, areas: ["中環", "Central"], priority: 3),
        PlanSpot(id: "pmq", nameZh: "元創方", nameEn: "PMQ", kindZh: "觀光", kindEn: "Sightseeing", durationZh: "1–2小時", durationEn: "1–2 hr", symbol: "bag.fill", startHex: 0x9A3412, endHex: 0xFDBA74, areas: ["中環", "上環", "Central", "Sheung Wan"], priority: 3),
        PlanSpot(id: "mplus", nameZh: "M+", nameEn: "M+", kindZh: "觀光", kindEn: "Sightseeing", durationZh: "2–3小時", durationEn: "2–3 hr", symbol: "square.grid.2x2.fill", startHex: 0x111827, endHex: 0x6B7280, areas: ["西九龍", "West Kowloon"], priority: 3),
        PlanSpot(id: "palace", nameZh: "香港故宮文化博物館", nameEn: "Hong Kong Palace Museum", kindZh: "觀光", kindEn: "Sightseeing", durationZh: "2–3小時", durationEn: "2–3 hr", symbol: "building.columns.fill", startHex: 0x7F1D1D, endHex: 0xFCA5A5, areas: ["西九龍", "West Kowloon"], priority: 3),
        PlanSpot(id: "lights", nameZh: "幻彩詠香江", nameEn: "Symphony of Lights", kindZh: "活動", kindEn: "Event", durationZh: "20分鐘", durationEn: "20 min", symbol: "moon.stars.fill", startHex: 0x1E3A8A, endHex: 0x818CF8, areas: ["尖沙咀", "中環", "維多利亞港", "Tsim Sha Tsui", "Central", "Victoria Harbour"], priority: 4),
        PlanSpot(id: "temple", nameZh: "廟街夜市", nameEn: "Temple Street Night Market", kindZh: "活動", kindEn: "Event", durationZh: "1–2小時", durationEn: "1–2 hr", symbol: "moon.stars.fill", startHex: 0x9F1239, endHex: 0xFB7185, areas: ["油麻地", "佐敦", "Yau Ma Tei", "Jordan"], priority: 4),
        PlanSpot(id: "ladies", nameZh: "女人街", nameEn: "Ladies' Market", kindZh: "觀光", kindEn: "Sightseeing", durationZh: "1–2小時", durationEn: "1–2 hr", symbol: "bag.fill", startHex: 0xBE185D, endHex: 0xF9A8D4, areas: ["旺角", "Mong Kok"], priority: 3),
        PlanSpot(id: "park", nameZh: "維多利亞公園", nameEn: "Victoria Park", kindZh: "觀光", kindEn: "Sightseeing", durationZh: "1小時", durationEn: "1 hr", symbol: "tree.fill", startHex: 0x166534, endHex: 0x86EFAC, areas: ["銅鑼灣", "Causeway Bay"], priority: 3),
        PlanSpot(id: "times", nameZh: "時代廣場", nameEn: "Times Square", kindZh: "觀光", kindEn: "Sightseeing", durationZh: "1–2小時", durationEn: "1–2 hr", symbol: "bag.fill", startHex: 0x1E293B, endHex: 0x94A3B8, areas: ["銅鑼灣", "Causeway Bay"], priority: 4),
        PlanSpot(id: "stanley", nameZh: "赤柱市集", nameEn: "Stanley Market", kindZh: "觀光", kindEn: "Sightseeing", durationZh: "1–2小時", durationEn: "1–2 hr", symbol: "bag.fill", startHex: 0x0F766E, endHex: 0x5EEAD4, areas: ["赤柱", "Stanley"], priority: 3),
        PlanSpot(id: "lanfong", nameZh: "蘭芳園", nameEn: "Lan Fong Yuen", kindZh: "餐廳", kindEn: "Restaurant", durationZh: "1小時", durationEn: "1 hr", symbol: "cup.and.saucer.fill", startHex: 0x9A3412, endHex: 0xFDBA74, areas: ["中環", "上環", "Central", "Sheung Wan"], priority: 5),
        PlanSpot(id: "dairy", nameZh: "澳洲牛奶公司", nameEn: "Australian Dairy Company", kindZh: "餐廳", kindEn: "Restaurant", durationZh: "1小時", durationEn: "1 hr", symbol: "fork.knife", startHex: 0x1D4ED8, endHex: 0xBFDBFE, areas: ["佐敦", "油麻地", "Jordan", "Yau Ma Tei"], priority: 5),
        PlanSpot(id: "timhowan", nameZh: "添好運", nameEn: "Tim Ho Wan", kindZh: "餐廳", kindEn: "Restaurant", durationZh: "1小時", durationEn: "1 hr", symbol: "fork.knife", startHex: 0xB45309, endHex: 0xFDE68A, areas: ["中環", "銅鑼灣", "旺角", "Central", "Causeway Bay", "Mong Kok"], priority: 5),
        PlanSpot(id: "seafood", nameZh: "西貢海鮮街", nameEn: "Sai Kung Seafood Street", kindZh: "餐廳", kindEn: "Restaurant", durationZh: "1–2小時", durationEn: "1–2 hr", symbol: "fork.knife", startHex: 0x0369A1, endHex: 0x7DD3FC, areas: ["西貢", "Sai Kung"], priority: 5),
        PlanSpot(id: "stanley-eats", nameZh: "赤柱海傍", nameEn: "Stanley Waterfront", kindZh: "餐廳", kindEn: "Restaurant", durationZh: "1小時", durationEn: "1 hr", symbol: "fork.knife", startHex: 0x0F766E, endHex: 0x99F6E4, areas: ["赤柱", "Stanley"], priority: 5),
        PlanSpot(id: "chekung", nameZh: "車公廟", nameEn: "Che Kung Temple", kindZh: "觀光", kindEn: "Sightseeing", durationZh: "1小時", durationEn: "1 hr", symbol: "building.2.fill", startHex: 0x9F1239, endHex: 0xFDA4AF, areas: ["沙田", "Sha Tin"], priority: 3),
        PlanSpot(id: "pier", nameZh: "西貢碼頭", nameEn: "Sai Kung Pier", kindZh: "觀光", kindEn: "Sightseeing", durationZh: "1小時", durationEn: "1 hr", symbol: "ferry", startHex: 0x155E75, endHex: 0x67E8F9, areas: ["西貢", "Sai Kung"], priority: 3),
    ]
}

private func holidayKey(_ date: Date, calendar: Calendar = hongKongCalendar()) -> String {
    let parts = calendar.dateComponents([.year, .month, .day], from: date)
    return String(format: "%04d%02d%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
}

/// Hong Kong general holidays from the 1823 calendar published on data.gov.hk.
private actor HKPublicHolidayCalendar {
    static let shared = HKPublicHolidayCalendar()

    private var memory: [Bool: [String: String]] = [:]
    private var inflight: [Bool: Task<[String: String], Never>] = [:]

    func holidays(chinese: Bool) async -> [String: String] {
        if let cached = memory[chinese] { return cached }
        if let existing = inflight[chinese] { return await existing.value }
        let task = Task<[String: String], Never> { await Self.load(chinese: chinese) }
        inflight[chinese] = task
        let loaded = await task.value
        inflight[chinese] = nil
        if !loaded.isEmpty { memory[chinese] = loaded }
        return loaded
    }

    private nonisolated static func load(chinese: Bool) async -> [String: String] {
        if let cached = readCache(chinese: chinese, maxAge: 7 * 24 * 60 * 60) { return cached }
        if let fresh = await fetch(chinese: chinese) { return fresh }
        if let stale = readCache(chinese: chinese, maxAge: .infinity) { return stale }
        return await fetch(chinese: !chinese) ?? [:]
    }

    private nonisolated static func fetch(chinese: Bool) async -> [String: String]? {
        let code = chinese ? "tc" : "en"
        guard let url = URL(string: "https://www.1823.gov.hk/common/ical/\(code).json") else { return nil }
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 12)
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        guard let (data, response) = try? await URLSession.shared.data(for: request),
              let http = response as? HTTPURLResponse,
              (200...299).contains(http.statusCode) else { return nil }
        let parsed = parse(data)
        guard !parsed.isEmpty else { return nil }
        if let file = cacheURL(chinese: chinese) {
            try? data.write(to: file, options: .atomic)
        }
        return parsed
    }

    private nonisolated static func readCache(chinese: Bool, maxAge: TimeInterval) -> [String: String]? {
        guard let file = cacheURL(chinese: chinese) else { return nil }
        guard let attributes = try? FileManager.default.attributesOfItem(atPath: file.path),
              let modified = attributes[.modificationDate] as? Date,
              Date().timeIntervalSince(modified) < maxAge,
              let data = try? Data(contentsOf: file) else { return nil }
        let parsed = parse(data)
        return parsed.isEmpty ? nil : parsed
    }

    private nonisolated static func cacheURL(chinese: Bool) -> URL? {
        FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first?
            .appendingPathComponent(chinese ? "hk-public-holidays-tc.json" : "hk-public-holidays-en.json")
    }

    nonisolated static func parse(_ data: Data) -> [String: String] {
        var payload = data
        if payload.starts(with: Data([0xEF, 0xBB, 0xBF])) {
            payload.removeFirst(3)
        }
        guard let root = try? JSONSerialization.jsonObject(with: payload) as? [String: Any],
              let calendars = root["vcalendar"] as? [[String: Any]] else { return [:] }
        var holidays: [String: String] = [:]
        for calendar in calendars {
            guard let events = calendar["vevent"] as? [[String: Any]] else { continue }
            for event in events {
                guard let start = dateToken(event["dtstart"]),
                      let summary = (event["summary"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines),
                      !summary.isEmpty else { continue }
                for key in dayKeys(from: start, until: dateToken(event["dtend"])) {
                    if holidays[key] == nil { holidays[key] = summary }
                }
            }
        }
        return holidays
    }

    private nonisolated static func dateToken(_ value: Any?) -> String? {
        if let text = value as? String { return normalized(text) }
        guard let items = value as? [Any] else { return nil }
        for item in items {
            if let text = item as? String, let token = normalized(text) { return token }
        }
        return nil
    }

    private nonisolated static func normalized(_ text: String) -> String? {
        let digits = text.filter(\.isNumber)
        guard digits.count >= 8 else { return nil }
        let token = String(digits.prefix(8))
        guard let year = Int(token.prefix(4)), (2000...2100).contains(year) else { return nil }
        return token
    }

    private nonisolated static func dayKeys(from start: String, until end: String?) -> [String] {
        guard let end, end > start, let startDate = date(start), let endDate = date(end) else { return [start] }
        let calendar = hongKongCalendar()
        var keys: [String] = []
        var cursor = startDate
        var steps = 0
        while cursor < endDate && steps < 16 {
            keys.append(holidayKey(cursor, calendar: calendar))
            guard let next = calendar.date(byAdding: .day, value: 1, to: cursor) else { break }
            cursor = next
            steps += 1
        }
        return keys.isEmpty ? [start] : keys
    }

    private nonisolated static func date(_ token: String) -> Date? {
        guard token.count == 8,
              let year = Int(token.prefix(4)),
              let month = Int(token.dropFirst(4).prefix(2)),
              let day = Int(token.suffix(2)) else { return nil }
        return hongKongCalendar().date(from: DateComponents(year: year, month: month, day: day))
    }
}

private func hongKongCalendar() -> Calendar {
    var calendar = Calendar(identifier: .gregorian)
    calendar.locale = Locale(identifier: "en_HK")
    calendar.timeZone = TimeZone(identifier: "Asia/Hong_Kong") ?? .current
    calendar.firstWeekday = 2
    return calendar
}

private func localized(_ chinese: Bool, zh: String, en: String) -> String {
    chinese ? zh : en
}

private struct FlowChips: Layout {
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

#Preview {
    AIPlanFlow()
}
