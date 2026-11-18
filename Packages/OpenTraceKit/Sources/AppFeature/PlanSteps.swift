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
                    .foregroundStyle(selected ? Theme.onInk : Theme.textSecondary)
                    .padding(.horizontal, 14)
                    .frame(height: 32)
                    .background {
                        if selected {
                            Capsule()
                                .fill(Theme.ink)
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

/// Plan mode: one question per screen, like onboarding, ending with a request to plan.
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
            HStack(spacing: 4) {
                ForEach(steps) { item in
                    Capsule()
                        .fill(item.id <= current.id ? Theme.ink : Theme.fill)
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
            VStack(alignment: .leading, spacing: 24) {
                VStack(alignment: .leading, spacing: 8) {
                    Text(item.title(chinese: chinese))
                        .font(.title.weight(.heavy))
                        .foregroundStyle(Theme.textPrimary)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityAddTraits(.isHeader)
                    Text(item.subtitle(chinese: chinese))
                        .font(.subheadline)
                        .foregroundStyle(Theme.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if item.groups.isEmpty {
                    finalPage
                } else {
                    ForEach(item.groups) { group in
                        groupView(group, labelled: item.groups.count > 1)
                    }
                }
            }
            .padding(.horizontal, 24)
            .padding(.top, 20)
            .padding(.bottom, 16)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .scrollDismissesKeyboard(.interactively)
    }

    private func groupView(_ group: PlanBrief.Group, labelled: Bool) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            if labelled || group.multi {
                HStack(spacing: 6) {
                    if labelled {
                        Text(group.title(chinese: chinese))
                            .font(.headline)
                            .foregroundStyle(Theme.textPrimary)
                    }
                    if group.multi {
                        Text(chinese ? zh("可多選") : "Pick any")
                            .font(.caption)
                            .foregroundStyle(Theme.textSecondary)
                    }
                }
                .accessibilityElement(children: .combine)
                .accessibilityAddTraits(.isHeader)
            }
            ChipFlow(spacing: 8) {
                ForEach(group.options) { option in
                    let pick = PlanBrief.Pick(group: group, option: option)
                    XChip(brief.title(of: pick, chinese: chinese), selected: brief.isSelected(group, option.id)) {
                        UISelectionFeedbackGenerator().selectionChanged()
                        brief.toggle(group, option.id)
                    }
                }
            }
        }
    }

    private var finalPage: some View {
        VStack(alignment: .leading, spacing: 22) {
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

            VStack(alignment: .leading, spacing: 10) {
                Text(chinese ? zh("你的選擇") : "Your choices")
                    .font(.headline)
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
                            XChip(brief.title(of: pick, chinese: chinese), selected: true) {
                                go(to: PlanBrief.step(for: pick.group))
                            }
                            .accessibilityHint(chinese ? zh("返回修改") : "Goes back to change this")
                        }
                    }
                }
            }
        }
    }

    private var footer: some View {
        Group {
            if isLast {
                InkButton(chinese ? zh("規劃路線") : "Plan my route", symbol: "sparkles", isLoading: planning) {
                    noteFocused = false
                    onFinish()
                }
                .disabled(!canFinish)
                .opacity(canFinish || planning ? 1 : 0.45)
            } else {
                let picked = brief.hasPicks(in: current)
                InkButton(picked ? (chinese ? zh("下一步") : "Next") : (chinese ? zh("略過") : "Skip")) {
                    go(to: current.id + 1)
                }
            }
        }
        .padding(.horizontal, 24)
        .padding(.top, 8)
        .padding(.bottom, 12)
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
