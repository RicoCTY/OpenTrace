import SwiftUI
import UIKit
import WTCore
import WTDesignSystem

enum PlannerMode: CaseIterable, Identifiable {
    case chat
    case plan

    var id: Self { self }

    func title(chinese: Bool) -> String {
        switch self {
        case .chat: chinese ? zh("聊天") : "Chat"
        case .plan: chinese ? zh("規劃") : "Plan"
        }
    }
}

/// Chat / Plan switch: a liquid glass capsule with a grey pill under the current mode.
/// Tap a side, or drag the pill across, to switch.
struct PlannerModeSwitch: View {
    static let height: CGFloat = 44
    private static let inset: CGFloat = 4
    private static let segment: CGFloat = 68

    @Binding var mode: PlannerMode
    var chinese: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private let modes = PlannerMode.allCases

    var body: some View {
        let index = modes.firstIndex(of: mode) ?? 0
        ZStack(alignment: .leading) {
            Capsule()
                .fill(Self.pillFill)
                .frame(width: Self.segment, height: Self.height - Self.inset * 2)
                .offset(x: Self.inset + Self.segment * CGFloat(index))
            HStack(spacing: 0) {
                ForEach(modes) { item in
                    let selected = item == mode
                    Text(item.title(chinese: chinese))
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(selected ? Theme.textPrimary : Theme.textSecondary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                        .frame(width: Self.segment, height: Self.height)
                        .contentShape(Rectangle())
                        .onTapGesture { choose(item) }
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel(item.title(chinese: chinese))
                        .accessibilityAddTraits(selected ? [.isSelected, .isButton] : .isButton)
                        .accessibilityAction { choose(item) }
                }
            }
            .padding(.horizontal, Self.inset)
        }
        .frame(width: Self.segment * CGFloat(modes.count) + Self.inset * 2, height: Self.height)
        .contentShape(Capsule())
        .gesture(
            DragGesture(minimumDistance: 8)
                .onChanged { value in
                    let slot = Int((value.location.x - Self.inset) / Self.segment)
                    choose(modes[min(modes.count - 1, max(0, slot))])
                }
        )
        .modifier(SwitchGlass())
    }

    private func choose(_ item: PlannerMode) {
        guard mode != item else { return }
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        withAnimation(reduceMotion ? nil : .smooth(duration: 0.28)) { mode = item }
    }

    /// The tab bar's grey pill, so the two switches read alike.
    private static let pillFill = Color(uiColor: UIColor { traits in
        traits.userInterfaceStyle == .dark
            ? UIColor(white: 0.24, alpha: 0.92)
            : UIColor(white: 0.925, alpha: 0.92)
    })
}

/// Not `.interactive()`, for the same reason as the tab bar: the press glow hides the grey pill.
private struct SwitchGlass: ViewModifier {
    func body(content: Content) -> some View {
        if #available(iOS 26, *) {
            content.glassEffect(.regular, in: Capsule())
        } else {
            content.background(.regularMaterial, in: Capsule())
        }
    }
}

/// Plan mode asks for the route in order: who, why, personality, time, place, limits, then a review.
struct PlanSteps: View {
    @Binding var brief: PlanBrief
    @Binding var step: Int
    @Binding var note: String
    var chinese: Bool
    var planning: Bool
    var onFinish: () -> Void

    @State private var forward = true
    @FocusState private var noteFocused: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var steps: [PlanBrief.Step] { PlanBrief.steps }
    private var current: PlanBrief.Step { steps[min(max(step, 0), steps.count - 1)] }
    private var isLast: Bool { current.id == steps.count - 1 }

    private var canFinish: Bool {
        !planning && (!brief.isEmpty || !note.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
    }

    var body: some View {
        VStack(spacing: 0) {
            progress
            Text(current.title(chinese: chinese))
                .font(.title2.weight(.heavy))
                .foregroundStyle(Theme.textPrimary)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)
                .padding(.horizontal, 16)
                .padding(.top, 12)
                .padding(.bottom, 4)
                .frame(maxWidth: .infinity, minHeight: 64, alignment: .topLeading)
                .background(Theme.surface)
                .animation(nil, value: current.id)
            ZStack {
                page(current)
                    .id(current.id)
                    .transition(pageTransition)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .clipped()
            footer
        }
        .background(Theme.surface)
    }

    private var pageTransition: AnyTransition {
        guard !reduceMotion else { return .opacity }
        return .asymmetric(
            insertion: .move(edge: forward ? .trailing : .leading).combined(with: .opacity),
            removal: .move(edge: forward ? .leading : .trailing).combined(with: .opacity)
        )
    }

    /// One segment per page, centred. The step count is not shown.
    private var progress: some View {
        ZStack {
            HStack(spacing: 5) {
                ForEach(steps) { item in
                    Capsule()
                        .fill(item.id <= current.id ? Theme.brand : Theme.stroke)
                        .frame(width: 28, height: 4)
                }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(chinese ? zh("第 \(current.id + 1) 步，共 \(steps.count) 步") : "Step \(current.id + 1) of \(steps.count)")
            HStack {
                XIconButton("chevron.left", label: chinese ? zh("上一步") : "Back", size: 18) { go(to: current.id - 1) }
                    .opacity(current.id == 0 ? 0 : 1)
                    .disabled(current.id == 0)
                Spacer(minLength: 0)
            }
        }
        .padding(.horizontal, 6)
        .padding(.top, 4)
    }

    private func page(_ item: PlanBrief.Step) -> some View {
        let groups = item.groups.filter { brief.shows($0) }
        return ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                ForEach(groups) { group in
                    groupCard(group, showsTitle: item.groups.count > 1)
                }
                if item.id == steps.count - 1 {
                    reviewTable { go(to: PlanBrief.step(for: $0)) }
                    noteCard
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 8)
            .padding(.bottom, 20)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .scrollDismissesKeyboard(.interactively)
    }

    private func groupCard(_ group: PlanBrief.Group, showsTitle: Bool) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            if showsTitle || group.multi {
                HStack(spacing: 8) {
                    if showsTitle {
                        Text(group.title(chinese: chinese))
                            .font(.subheadline.weight(.bold))
                            .foregroundStyle(Theme.textPrimary)
                    }
                    Spacer(minLength: 8)
                    if group.multi {
                        Text(chinese ? zh("可多選") : "Pick any")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(Theme.brandText)
                    }
                }
                .accessibilityElement(children: .combine)
                .accessibilityAddTraits(showsTitle ? .isHeader : [])
            }
            LazyVGrid(
                columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)],
                spacing: 8
            ) {
                ForEach(brief.options(for: group)) { option in
                    optionTile(group, option)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func optionTile(_ group: PlanBrief.Group, _ option: PlanBrief.Option) -> some View {
        let selected = brief.isSelected(group, option.id)
        let title = brief.title(of: PlanBrief.Pick(group: group, option: option), chinese: chinese)
        return Button {
            UISelectionFeedbackGenerator().selectionChanged()
            var transaction = Transaction()
            transaction.disablesAnimations = true
            withTransaction(transaction) {
                brief.toggle(group, option.id)
            }
        } label: {
            HStack(spacing: 8) {
                Image(systemName: option.symbol)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(Theme.brandText)
                    .frame(width: 18, height: 18)
                    .accessibilityHidden(true)
                Text(title)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Theme.textPrimary)
                    .multilineTextAlignment(.leading)
                    .lineLimit(2)
                    .minimumScaleFactor(0.8)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            .frame(maxWidth: .infinity, minHeight: 64, alignment: .leading)
            .background(
                selected ? Theme.brandSubtle : Theme.surface,
                in: RoundedRectangle(cornerRadius: 14, style: .continuous)
            )
            .overlay {
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .stroke(selected ? Theme.brand : Theme.stroke, lineWidth: selected ? 1.5 : 1)
            }
        }
        .buttonStyle(XPress())
        .accessibilityLabel(title)
        .accessibilityAddTraits(selected ? [.isSelected, .isButton] : .isButton)
        .accessibilityHint(group.multi
            ? (chinese ? zh("可與其他選項一併選擇") : "Can be combined with other choices")
            : (chinese ? zh("只可選擇一項") : "Only one choice in this group"))
    }

    private var noteCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(chinese ? zh("還想加上甚麼？") : "Anything else?")
                .font(.subheadline.weight(.bold))
                .foregroundStyle(Theme.textPrimary)
                .accessibilityAddTraits(.isHeader)
            TextField(
                chinese ? zh("例如：想經過 PMQ，傍晚看日落") : "e.g. Pass by PMQ, end with the sunset",
                text: $note,
                axis: .vertical
            )
            .font(.body)
            .lineLimit(3...6)
            .focused($noteFocused)
            .padding(14)
            .background(Theme.surface, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .stroke(Theme.stroke, lineWidth: 1)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func reviewTable(edit: @escaping (PlanBrief.Group) -> Void) -> some View {
        let rows = brief.reviewRows(chinese: chinese)
        return VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 12) {
                Text(chinese ? zh("項目") : "Choice")
                    .frame(maxWidth: .infinity, alignment: .leading)
                Text(chinese ? zh("你的選擇") : "Yours")
                    .frame(maxWidth: .infinity, alignment: .leading)
                Color.clear.frame(width: 12)
            }
            .font(.caption.weight(.bold))
            .foregroundStyle(Theme.textSecondary)
            .padding(.bottom, 4)
            .accessibilityHidden(true)
            if rows.isEmpty {
                Text(chinese ? zh("未有選擇。你可以返回上一步，或在下面寫下要求。") : "Nothing picked yet. Go back a step, or write what you want below.")
                    .font(.subheadline)
                    .foregroundStyle(Theme.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.vertical, 8)
            } else {
                ForEach(rows) { row in
                    VStack(spacing: 0) {
                        Button {
                            edit(row.group)
                        } label: {
                            HStack(alignment: .firstTextBaseline, spacing: 12) {
                                Text(row.title)
                                    .font(.subheadline)
                                    .foregroundStyle(Theme.textSecondary)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                Text(row.value)
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(Theme.textPrimary)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .fixedSize(horizontal: false, vertical: true)
                                Image(systemName: "chevron.right")
                                    .font(.caption.weight(.bold))
                                    .foregroundStyle(Theme.brandText)
                            }
                            .padding(.vertical, 12)
                            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(XPress())
                        .accessibilityElement(children: .combine)
                        .accessibilityHint(chinese ? zh("返回修改") : "Goes back to change this")
                        if row.id != rows.last?.id {
                            Hairline()
                        }
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var footer: some View {
        VStack(spacing: 0) {
            Hairline()
            Group {
                if isLast {
                    planButton(
                        chinese ? zh("規劃路線") : "Plan my route",
                        symbol: "sparkles",
                        filled: true,
                        loading: planning
                    ) {
                        noteFocused = false
                        onFinish()
                    }
                    .disabled(!canFinish)
                    .opacity(canFinish || planning ? 1 : 0.4)
                } else {
                    let picked = brief.hasPicks(in: current)
                    planButton(
                        picked ? (chinese ? zh("下一步") : "Next") : (chinese ? zh("略過") : "Skip"),
                        symbol: picked ? "arrow.right" : nil,
                        filled: picked
                    ) {
                        go(to: current.id + 1)
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 12)
            .padding(.bottom, 12)
        }
        .background(Theme.surface)
    }

    private func planButton(
        _ title: String,
        symbol: String?,
        filled: Bool,
        loading: Bool = false,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            ZStack {
                HStack(spacing: 6) {
                    if let symbol { Image(systemName: symbol) }
                    Text(title).lineLimit(1)
                }
                .opacity(loading ? 0 : 1)
                if loading { ProgressView().tint(filled ? Theme.onBrand : Theme.brand) }
            }
            .font(.body.weight(.bold))
            .foregroundStyle(filled ? Theme.onBrand : Theme.brandText)
            .frame(maxWidth: .infinity)
            .frame(height: 52)
            .background {
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(filled ? Theme.brand : Theme.surface)
            }
            .overlay {
                if !filled {
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .stroke(Theme.brand.opacity(0.45), lineWidth: 1.5)
                }
            }
        }
        .buttonStyle(XPress())
        .disabled(loading)
        .accessibilityLabel(title)
    }

    private func go(to target: Int) {
        let clamped = min(max(target, 0), steps.count - 1)
        guard clamped != current.id else { return }
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        noteFocused = false
        forward = clamped > current.id
        withAnimation(reduceMotion ? nil : .smooth(duration: 0.3)) { step = clamped }
    }
}

#Preview {
    @Previewable @State var brief = PlanBrief()
    @Previewable @State var step = 0
    @Previewable @State var note = ""
    PlanSteps(brief: $brief, step: $step, note: $note, chinese: false, planning: false, onFinish: {})
}
