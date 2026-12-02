import SwiftUI
import UIKit
import WTCore
import WTDesignSystem

/// The guide's bottom card: a few related questions per page, then the choices as a table.
struct GuideCard: View {
    @Binding var brief: PlanBrief
    var chinese: Bool
    var planning: Bool
    var onFinish: () -> Void
    var onClose: () -> Void

    @State private var step = 0

    private var steps: [PlanBrief.Step] { PlanBrief.steps }
    private var current: PlanBrief.Step { steps[min(max(step, 0), steps.count - 1)] }
    private var isReview: Bool { current.groups.isEmpty }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            header
            ViewThatFits(in: .vertical) {
                page
                ScrollView { page }
                    .scrollIndicators(.hidden)
            }
            .frame(maxHeight: 460)
            .id(step)
            footer
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.surface, in: RoundedRectangle(cornerRadius: 32, style: .continuous))
        .shadow(color: .black.opacity(0.08), radius: 24, y: 8)
        .shadow(color: .black.opacity(0.04), radius: 2, y: 1)
        .layoutPriority(1)
    }

    @ViewBuilder
    private var page: some View {
        if isReview {
            reviewTable
        } else {
            VStack(alignment: .leading, spacing: 18) {
                ForEach(current.groups.filter { brief.shows($0) }) { group in
                    section(group)
                }
            }
            .padding(.horizontal, 2)
            .padding(.vertical, 2)
        }
    }

    private func section(_ group: PlanBrief.Group) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Text(group.title(chinese: chinese))
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(Theme.textPrimary)
                    .accessibilityAddTraits(.isHeader)
                Spacer(minLength: 8)
                if group.multi {
                    Text(chinese ? zh("可多選") : "Pick any")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(Theme.brandText)
                }
            }
            LazyVGrid(
                columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)],
                spacing: 8
            ) {
                ForEach(brief.options(for: group)) { option in
                    row(group, option)
                }
            }
        }
    }

    private var header: some View {
        HStack(alignment: .top, spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text(current.title(chinese: chinese))
                    .font(.headline.weight(.bold))
                    .foregroundStyle(Theme.textPrimary)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityAddTraits(.isHeader)
                Text(current.subtitle(chinese: chinese))
                    .font(.footnote)
                    .foregroundStyle(Theme.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                progress
                    .padding(.top, 4)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Button(action: onClose) {
                Image(systemName: "xmark")
                    .font(.system(size: 13, weight: .bold))
                    .foregroundStyle(Theme.textSecondary)
                    .frame(width: 32, height: 32)
                    .background(Theme.fill, in: Circle())
            }
            .buttonStyle(XPress())
            .accessibilityLabel(chinese ? zh("關閉") : "Close")
        }
    }

    private var progress: some View {
        HStack(spacing: 4) {
            ForEach(steps) { item in
                Capsule()
                    .fill(item.id <= current.id ? Theme.brand : Theme.stroke)
                    .frame(width: 20, height: 4)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(chinese ? zh("第 \(current.id + 1) 頁，共 \(steps.count) 頁") : "Page \(current.id + 1) of \(steps.count)")
    }

    private func row(_ group: PlanBrief.Group, _ option: PlanBrief.Option) -> some View {
        let selected = brief.isSelected(group, option.id)
        let title = brief.title(of: PlanBrief.Pick(group: group, option: option), chinese: chinese)
        return Button {
            UISelectionFeedbackGenerator().selectionChanged()
            brief.toggle(group, option.id)
        } label: {
            HStack(spacing: 8) {
                Text(title)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Theme.textPrimary)
                    .multilineTextAlignment(.leading)
                    .lineLimit(2)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Image(systemName: option.symbol)
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(Theme.brandText)
                    .frame(width: 28, height: 28)
                    .accessibilityHidden(true)
            }
            .padding(.horizontal, 12)
            .frame(maxWidth: .infinity, minHeight: 48, alignment: .leading)
            .background(selected ? Theme.brandSubtle : Theme.surface, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .stroke(selected ? Theme.brand : Theme.stroke, lineWidth: selected ? 1.5 : 1)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(XPress())
        .accessibilityLabel(title)
        .accessibilityAddTraits(selected ? [.isSelected, .isButton] : .isButton)
    }

    private var reviewTable: some View {
        let rows = brief.reviewRows(chinese: chinese)
        return VStack(alignment: .leading, spacing: 0) {
            if rows.isEmpty {
                Text(chinese ? zh("未有選擇，請返回作答。") : "Nothing picked yet. Go back and pick a few.")
                    .font(.subheadline)
                    .foregroundStyle(Theme.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                ForEach(rows) { row in
                    VStack(spacing: 0) {
                        Button {
                            jump(to: row.group)
                        } label: {
                            HStack(alignment: .firstTextBaseline, spacing: 12) {
                                Text(row.title)
                                    .font(.subheadline)
                                    .foregroundStyle(Theme.textSecondary)
                                    .frame(width: 96, alignment: .leading)
                                Text(row.value)
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(Theme.textPrimary)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .fixedSize(horizontal: false, vertical: true)
                                Image(systemName: "chevron.right")
                                    .font(.caption.weight(.bold))
                                    .foregroundStyle(Theme.brandText)
                            }
                            .padding(.vertical, 11)
                            .frame(minHeight: 44)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(XPress())
                        .accessibilityElement(children: .combine)
                        .accessibilityHint(chinese ? zh("返回修改") : "Goes back to change this")
                        if row.id != rows.last?.id { Hairline() }
                    }
                }
            }
        }
    }

    private var footer: some View {
        HStack {
            if isReview {
                capsuleButton(chinese ? zh("返回") : "Back", filled: false) { go(to: step - 1) }
                Spacer()
                Button(action: onFinish) {
                    HStack(spacing: 6) {
                        if planning {
                            ProgressView().tint(Theme.onBrand)
                        } else {
                            Image(systemName: "sparkles")
                            Text(chinese ? zh("規劃路線") : "Plan my route")
                        }
                    }
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Theme.onBrand)
                    .padding(.horizontal, 20)
                    .frame(height: 44)
                    .background(Theme.brand, in: Capsule())
                }
                .buttonStyle(XPress())
                .disabled(planning)
            } else {
                if step > 0 {
                    circleButton("chevron.left", label: chinese ? zh("上一頁") : "Back", filled: false) { go(to: step - 1) }
                }
                Spacer()
                let ready = brief.answersRequired(in: current)
                circleButton("arrow.right", label: chinese ? zh("下一頁") : "Next", filled: true) { go(to: step + 1) }
                    .opacity(ready ? 1 : 0.4)
                    .disabled(!ready)
            }
        }
    }

    private func capsuleButton(_ title: String, filled: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(filled ? Theme.onBrand : Theme.textSecondary)
                .padding(.horizontal, 18)
                .frame(height: 44)
                .background(filled ? Theme.brand : Theme.surface, in: Capsule())
                .overlay { if !filled { Capsule().stroke(Theme.stroke, lineWidth: 1) } }
        }
        .buttonStyle(XPress())
    }

    private func circleButton(_ symbol: String, label: String, filled: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 17, weight: .bold))
                .foregroundStyle(filled ? Theme.onBrand : Theme.textSecondary)
                .frame(width: 48, height: 48)
                .background(filled ? Theme.brand : Theme.surface, in: Circle())
                .overlay { if !filled { Circle().stroke(Theme.stroke, lineWidth: 1) } }
        }
        .buttonStyle(XPress())
        .accessibilityLabel(label)
    }

    private func go(to target: Int) {
        let clamped = min(max(target, 0), steps.count - 1)
        guard clamped != step else { return }
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        withAnimation(.smooth(duration: 0.25)) { step = clamped }
    }

    private func jump(to group: PlanBrief.Group) {
        go(to: PlanBrief.step(for: group))
    }
}
