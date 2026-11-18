import SwiftUI
import UIKit
import WTCore
import WTDesignSystem

/// The 3D scenes drawn for each kind of company.
enum GuideArt {
    static func image(forCompany id: String) -> String? {
        switch id {
        case "solo": "GuideSolo"
        case "partner": "GuideCouple"
        case "friends": "GuideFriends"
        case "kids": "GuideKids"
        case "seniors": "GuideParents"
        case "colleagues": "GuideColleagues"
        default: nil
        }
    }
}

/// The guide's bottom card: one question at a time, then the choices as a table and a note.
struct GuideCard: View {
    @Binding var brief: PlanBrief
    @Binding var note: String
    var chinese: Bool
    var planning: Bool
    var onFinish: () -> Void
    var onClose: () -> Void

    /// `nil` is the review page after the last question.
    @State private var current: PlanBrief.Group?
    @State private var history: [PlanBrief.Group?] = []
    @FocusState private var noteFocused: Bool

    init(
        brief: Binding<PlanBrief>,
        note: Binding<String>,
        chinese: Bool,
        planning: Bool,
        onFinish: @escaping () -> Void,
        onClose: @escaping () -> Void
    ) {
        _brief = brief
        _note = note
        self.chinese = chinese
        self.planning = planning
        self.onFinish = onFinish
        self.onClose = onClose
        let start: PlanBrief.Group? = brief.wrappedValue.hasPick(in: .company)
            ? Self.group(after: .company, in: brief.wrappedValue)
            : .company
        _current = State(initialValue: start)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            header
            if let group = current {
                let options = brief.options(for: group)
                ScrollView {
                    LazyVGrid(
                        columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)],
                        spacing: 8
                    ) {
                        ForEach(options) { option in
                            row(group, option)
                        }
                    }
                    .padding(.horizontal, 6)
                    .padding(.vertical, 4)
                }
                .scrollIndicators(.hidden)
                .frame(maxHeight: listHeight(options.count, roomy: group == .company))
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 14) {
                        reviewTable
                        noteField
                    }
                }
                .scrollIndicators(.hidden)
                .scrollDismissesKeyboard(.interactively)
                .frame(maxHeight: 360)
            }
            footer
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.surface, in: RoundedRectangle(cornerRadius: 32, style: .continuous))
        .shadow(color: .black.opacity(0.08), radius: 24, y: 8)
        .shadow(color: .black.opacity(0.04), radius: 2, y: 1)
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .center, spacing: 12) {
                Text(current?.question(chinese: chinese) ?? (chinese ? zh("這是你的行程，還有其他要求嗎？") : "Here's your trip. Anything else?"))
                    .font(.headline.weight(.bold))
                    .foregroundStyle(Theme.textPrimary)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .accessibilityAddTraits(.isHeader)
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
            if let group = current, group.multi {
                Text(chinese ? zh("可多選") : "Pick any")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Theme.brandText)
            }
        }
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
                art(group, option)
            }
            .padding(.horizontal, 12)
            .frame(maxWidth: .infinity, minHeight: group == .company ? 64 : 48, alignment: .leading)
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

    @ViewBuilder
    private func art(_ group: PlanBrief.Group, _ option: PlanBrief.Option) -> some View {
        if group == .company, let name = GuideArt.image(forCompany: option.id) {
            Image(name, bundle: .main)
                .resizable()
                .scaledToFill()
                .frame(width: 52, height: 44)
                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                .accessibilityHidden(true)
        } else {
            Image(systemName: option.symbol)
                .font(.system(size: 18, weight: .semibold))
                .foregroundStyle(Theme.brandText)
                .frame(width: 28, height: 28)
                .accessibilityHidden(true)
        }
    }

    private var reviewTable: some View {
        let rows = brief.reviewRows(chinese: chinese)
        return VStack(alignment: .leading, spacing: 0) {
            if rows.isEmpty {
                Text(chinese ? zh("未有選擇。你可以返回，或在下面寫下要求。") : "Nothing picked yet. Go back, or write what you want below.")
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

    private var noteField: some View {
        TextField(
            chinese ? zh("其他要求，例如：想經過 PMQ，傍晚看日落") : "Anything else, e.g. pass by PMQ, end with the sunset",
            text: $note,
            axis: .vertical
        )
        .font(.body)
        .lineLimit(2...4)
        .focused($noteFocused)
        .padding(14)
        .background(Theme.fill, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    private var footer: some View {
        HStack {
            if current == nil {
                capsuleButton(chinese ? zh("返回") : "Back", filled: false) { back() }
                Spacer()
                Button {
                    noteFocused = false
                    onFinish()
                } label: {
                    HStack(spacing: 6) {
                        if planning {
                            ProgressView().tint(Theme.onBrand)
                        } else {
                            Image(systemName: "sparkles")
                            Text(chinese ? zh("規劃路線") : "Plan my route")
                        }
                    }
                    .font(.body.weight(.bold))
                    .foregroundStyle(Theme.onBrand)
                    .padding(.horizontal, 22)
                    .frame(height: 48)
                    .background(Theme.brand, in: Capsule())
                }
                .buttonStyle(XPress())
                .disabled(planning)
            } else {
                let canSkip = current?.optional == true
                if history.isEmpty {
                    if canSkip {
                        capsuleButton(chinese ? zh("略過") : "Skip", filled: false) { skip() }
                    }
                } else {
                    HStack(spacing: 8) {
                        circleButton("chevron.left", label: chinese ? zh("上一題") : "Back", filled: false) { back() }
                        if canSkip {
                            capsuleButton(chinese ? zh("略過") : "Skip", filled: false) { skip() }
                        }
                    }
                }
                Spacer()
                let picked = current.map { brief.hasPick(in: $0) } ?? false
                circleButton("arrow.right", label: chinese ? zh("下一題") : "Next", filled: true) { advance() }
                    .opacity(picked ? 1 : 0.4)
                    .disabled(!picked)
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

    /// Short lists stay as tall as their rows. Longer ones scroll instead of filling the screen.
    private func listHeight(_ count: Int, roomy: Bool) -> CGFloat {
        let rows = CGFloat((count + 1) / 2)
        let row: CGFloat = roomy ? 76 : 60
        return min(rows * row, roomy ? 320 : 240)
    }

    private func advance() {
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        history.append(current)
        withAnimation(.smooth(duration: 0.25)) {
            current = Self.group(after: current, in: brief)
        }
    }

    private func skip() {
        if let current { brief.clear(current) }
        advance()
    }

    private func back() {
        guard let previous = history.popLast() else { return }
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        noteFocused = false
        withAnimation(.smooth(duration: 0.25)) { current = previous }
    }

    private func jump(to group: PlanBrief.Group) {
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        history.append(current)
        withAnimation(.smooth(duration: 0.25)) { current = group }
    }

    private static func group(after group: PlanBrief.Group?, in brief: PlanBrief) -> PlanBrief.Group? {
        let all = PlanBrief.Group.allCases
        let start = group.flatMap { all.firstIndex(of: $0) }.map { $0 + 1 } ?? 0
        guard start < all.count else { return nil }
        return all[start...].first { brief.shows($0) }
    }
}
