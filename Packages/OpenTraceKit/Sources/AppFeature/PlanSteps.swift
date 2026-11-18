import SwiftUI
import UIKit
import WTCore
import WTDesignSystem

enum PlannerMode: CaseIterable, Identifiable {
    case chat
    case plan

    var id: Self { self }

    var symbol: String {
        switch self {
        case .chat: "bubble.left"
        case .plan: "checklist"
        }
    }

    func title(chinese: Bool) -> String {
        switch self {
        case .chat: chinese ? zh("聊天") : "Chat"
        case .plan: chinese ? zh("規劃") : "Plan"
        }
    }
}

/// The Chat / Plan switch in the middle of the AI tab's header.
struct PlannerModeSwitch: View {
    @Binding var mode: PlannerMode
    var chinese: Bool
    @Namespace private var thumb
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        HStack(spacing: 0) {
            ForEach(PlannerMode.allCases) { item in
                let selected = item == mode
                Button {
                    guard mode != item else { return }
                    UIImpactFeedbackGenerator(style: .light).impactOccurred()
                    withAnimation(reduceMotion ? nil : .smooth(duration: 0.28)) { mode = item }
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: item.symbol).font(.system(size: 13, weight: .bold))
                        Text(item.title(chinese: chinese)).lineLimit(1)
                    }
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(selected ? Theme.onBrand : Theme.textSecondary)
                    .padding(.horizontal, 14)
                    .frame(height: 32)
                    .background {
                        if selected {
                            Capsule()
                                .fill(Theme.brand)
                                .matchedGeometryEffect(id: "thumb", in: thumb)
                        }
                    }
                    .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(selected ? [.isSelected, .isButton] : .isButton)
            }
        }
        .padding(3)
        .background(Theme.fill, in: Capsule())
    }
}

/// Plan mode: five screens of choices, laid out like the home cards, ending with a request to plan.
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
            ZStack {
                page(current)
                    .id(current.id)
                    .transition(pageTransition)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .clipped()
            footer
        }
        .background(Theme.background)
    }

    private var pageTransition: AnyTransition {
        guard !reduceMotion else { return .opacity }
        return .asymmetric(
            insertion: .move(edge: forward ? .trailing : .leading).combined(with: .opacity),
            removal: .move(edge: forward ? .leading : .trailing).combined(with: .opacity)
        )
    }

    private var progress: some View {
        HStack(spacing: 10) {
            XIconButton("chevron.left", label: chinese ? zh("上一步") : "Back", size: 18) { go(to: current.id - 1) }
                .opacity(current.id == 0 ? 0 : 1)
                .disabled(current.id == 0)
            HStack(spacing: 5) {
                ForEach(steps) { item in
                    Capsule()
                        .fill(item.id <= current.id ? Theme.brand : Theme.stroke)
                        .frame(height: 4)
                }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(chinese ? zh("第 \(current.id + 1) 步，共 \(steps.count) 步") : "Step \(current.id + 1) of \(steps.count)")
            Text("\(current.id + 1)/\(steps.count)")
                .font(.footnote.weight(.semibold).monospacedDigit())
                .foregroundStyle(Theme.textSecondary)
                .frame(minWidth: 36, alignment: .trailing)
                .padding(.trailing, 14)
                .accessibilityHidden(true)
        }
        .padding(.leading, 6)
        .padding(.top, 4)
    }

    private func page(_ item: PlanBrief.Step) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                pageHeader(item)
                ForEach(item.groups) { group in
                    groupCard(group)
                }
                if item.id == steps.count - 1 {
                    noteCard
                    summaryCard
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 8)
            .padding(.bottom, 20)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .scrollDismissesKeyboard(.interactively)
    }

    private func pageHeader(_ item: PlanBrief.Step) -> some View {
        HStack(alignment: .center, spacing: 14) {
            AppLogoMark(size: 52)
            VStack(alignment: .leading, spacing: 4) {
                Text(item.title(chinese: chinese))
                    .font(.title2.weight(.heavy))
                    .foregroundStyle(Theme.textPrimary)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityAddTraits(.isHeader)
                Text(item.subtitle(chinese: chinese))
                    .font(.subheadline)
                    .foregroundStyle(Theme.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 4)
        .padding(.bottom, 2)
    }

    private func groupCard(_ group: PlanBrief.Group) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                Text(group.title(chinese: chinese))
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(Theme.textPrimary)
                Spacer(minLength: 8)
                if group.multi {
                    Text(chinese ? zh("可多選") : "Pick any")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(Theme.brandText)
                }
            }
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isHeader)
            let columns = columnCount(group)
            if columns == 1 {
                VStack(spacing: 8) {
                    ForEach(group.options) { option in
                        optionTile(group, option, columns: columns)
                    }
                }
            } else {
                LazyVGrid(
                    columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: columns),
                    spacing: 8
                ) {
                    ForEach(group.options) { option in
                        optionTile(group, option, columns: columns)
                    }
                }
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.surface, in: RoundedRectangle(cornerRadius: HomeShape.tile, style: .continuous))
        .homeCardShadow()
    }

    /// Short labels sit in a grid. Longer place and food names stay one row so they can wrap.
    private func columnCount(_ group: PlanBrief.Group) -> Int {
        switch group {
        case .mbti: 4
        case .time, .length, .people, .budget, .transport, .pace: 2
        default: 1
        }
    }

    private func optionTile(_ group: PlanBrief.Group, _ option: PlanBrief.Option, columns: Int) -> some View {
        let selected = brief.isSelected(group, option.id)
        let title = brief.title(of: PlanBrief.Pick(group: group, option: option), chinese: chinese)
        let compact = columns > 2
        return Button {
            UISelectionFeedbackGenerator().selectionChanged()
            brief.toggle(group, option.id)
        } label: {
            HStack(spacing: compact ? 4 : 10) {
                Image(systemName: option.symbol)
                    .font(.system(size: compact ? 12 : 15, weight: .semibold))
                    .foregroundStyle(Theme.brandText)
                    .frame(width: compact ? 16 : 34, height: compact ? 16 : 34)
                    .background {
                        if !compact {
                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                .fill(selected ? Theme.surface : Theme.brandSubtle)
                        }
                    }
                    .accessibilityHidden(true)
                Text(title)
                    .font(compact ? .caption.weight(.bold) : .subheadline.weight(.semibold))
                    .foregroundStyle(Theme.textPrimary)
                    .multilineTextAlignment(.leading)
                    .lineLimit(compact ? 1 : 2)
                    .minimumScaleFactor(0.8)
                    .frame(maxWidth: .infinity, alignment: .leading)
                if selected, columns == 1 {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.system(size: 18, weight: .semibold))
                        .foregroundStyle(Theme.brand)
                        .accessibilityHidden(true)
                }
            }
            .padding(.horizontal, compact ? 6 : 10)
            .padding(.vertical, compact ? 0 : 8)
            .frame(maxWidth: .infinity, minHeight: compact ? 44 : 52, alignment: .leading)
            .background(
                selected ? Theme.brandSubtle : Theme.fill,
                in: RoundedRectangle(cornerRadius: compact ? 12 : 14, style: .continuous)
            )
            .overlay {
                RoundedRectangle(cornerRadius: compact ? 12 : 14, style: .continuous)
                    .stroke(selected ? Theme.brand : Color.clear, lineWidth: 1.5)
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
            Text(chinese ? zh("其他要求") : "A note")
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
            .background(Theme.fill, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.surface, in: RoundedRectangle(cornerRadius: HomeShape.tile, style: .continuous))
        .homeCardShadow()
    }

    private var summaryCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(chinese ? zh("你的選擇") : "Your choices")
                .font(.subheadline.weight(.bold))
                .foregroundStyle(Theme.textPrimary)
                .accessibilityAddTraits(.isHeader)
            if brief.isEmpty {
                Text(chinese ? zh("未有選擇。你可以返回上一步，或直接寫下要求。") : "Nothing picked yet. Go back a step, or just write what you want.")
                    .font(.subheadline)
                    .foregroundStyle(Theme.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                ChipFlow(spacing: 8) {
                    ForEach(brief.ordered) { pick in
                        choicePill(pick)
                    }
                }
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.surface, in: RoundedRectangle(cornerRadius: HomeShape.tile, style: .continuous))
        .homeCardShadow()
    }

    private func choicePill(_ pick: PlanBrief.Pick) -> some View {
        let title = brief.title(of: pick, chinese: chinese)
        return Button {
            go(to: PlanBrief.step(for: pick.group))
        } label: {
            HStack(spacing: 6) {
                Image(systemName: pick.option.symbol)
                    .font(.system(size: 12, weight: .bold))
                Text(title)
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(1)
            }
            .foregroundStyle(Theme.brandText)
            .padding(.horizontal, 12)
            .frame(height: 36)
            .background(Theme.brandSubtle, in: Capsule())
        }
        .buttonStyle(XPress())
        .accessibilityLabel(title)
        .accessibilityHint(chinese ? zh("返回修改") : "Goes back to change this")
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
        .background(Theme.background)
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

/// Lays chips left to right and wraps them onto new rows.
struct ChipFlow: Layout {
    var spacing: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let rows = arrange(width: proposal.width ?? .infinity, subviews: subviews)
        let height = rows.last.map { $0.y + $0.height } ?? 0
        let width = rows.map(\.width).max() ?? 0
        return CGSize(width: proposal.width ?? width, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for row in arrange(width: bounds.width, subviews: subviews) {
            var x = bounds.minX
            for index in row.indices {
                let size = subviews[index].sizeThatFits(.unspecified)
                subviews[index].place(at: CGPoint(x: x, y: bounds.minY + row.y), proposal: ProposedViewSize(size))
                x += size.width + spacing
            }
        }
    }

    private struct Row {
        var indices: [Int] = []
        var y: CGFloat = 0
        var width: CGFloat = 0
        var height: CGFloat = 0
    }

    private func arrange(width: CGFloat, subviews: Subviews) -> [Row] {
        var rows: [Row] = []
        var row = Row()
        for index in subviews.indices {
            let size = subviews[index].sizeThatFits(.unspecified)
            if !row.indices.isEmpty, row.width + spacing + size.width > width {
                rows.append(row)
                row = Row(y: row.y + row.height + spacing)
            }
            row.width = row.indices.isEmpty ? size.width : row.width + spacing + size.width
            row.height = max(row.height, size.height)
            row.indices.append(index)
        }
        if !row.indices.isEmpty { rows.append(row) }
        return rows
    }
}
