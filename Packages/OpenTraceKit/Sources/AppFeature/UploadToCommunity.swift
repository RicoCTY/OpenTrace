import SwiftUI
import UIKit
import WTCore
import WTDesignSystem
import WTMap

enum CommunityGuidelines {
    static let acceptedKey = "opentrace.guidelinesAccepted"
}

/// Opens the post editor for the route in `request`. Posting hands back the route with the edited
/// words and the tags.
private struct UploadComposerPresenter: ViewModifier {
    @Binding var request: Itinerary?
    var chinese: Bool
    var onUpload: (Itinerary, [String]) -> Void

    func body(content: Content) -> some View {
        content
            .sheet(item: $request) { plan in
                PostComposer(plan: plan, chinese: chinese) { edited, tags in
                    request = nil
                    onUpload(edited, tags)
                } onCancel: {
                    request = nil
                }
                .presentationDetents([.large])
                .presentationCornerRadius(28)
                .interactiveDismissDisabled()
            }
    }
}

extension View {
    func uploadComposer(_ request: Binding<Itinerary?>, chinese: Bool, onUpload: @escaping (Itinerary, [String]) -> Void) -> some View {
        modifier(UploadComposerPresenter(request: request, chinese: chinese, onUpload: onUpload))
    }
}

/// Writes the community post for a route. The AI drafts the title, caption, tags and a tip for every
/// stop as soon as it opens; every word stays editable, and "Rewrite" asks for a fresh draft.
struct PostComposer: View {
    let plan: Itinerary
    var chinese: Bool
    var onPost: (Itinerary, [String]) -> Void
    var onCancel: () -> Void

    @AppStorage(CommunityGuidelines.acceptedKey) private var accepted = false
    @State private var title: String
    @State private var caption: String
    @State private var pairedTitle: String
    @State private var pairedCaption: String
    @State private var tags: [String] = []
    @State private var newTag = ""
    @State private var tips: [String: String]
    @State private var pairedTips: [String: String]
    @State private var writing = false
    @State private var translating = false
    @State private var aiNote: String?
    /// Set once the user types, so the first AI draft doesn't overwrite their words.
    @State private var touched = false
    @State private var askingGuidelines = false
    @FocusState private var focus: Field?

    private enum Field: Hashable { case title, caption, tag, tip(String) }

    init(plan: Itinerary, chinese: Bool, onPost: @escaping (Itinerary, [String]) -> Void, onCancel: @escaping () -> Void) {
        self.plan = plan
        self.chinese = chinese
        self.onPost = onPost
        self.onCancel = onCancel
        _title = State(initialValue: plan.localizedTitle(chinese: chinese))
        _caption = State(initialValue: plan.localizedSummary(chinese: chinese))
        _pairedTitle = State(initialValue: plan.localizedTitle(chinese: !chinese))
        _pairedCaption = State(initialValue: plan.localizedSummary(chinese: !chinese))
        _tips = State(initialValue: Dictionary(plan.stops.map { ($0.id, $0.localizedTip(chinese: chinese)) }, uniquingKeysWith: { first, _ in first }))
        _pairedTips = State(initialValue: Dictionary(plan.stops.map { ($0.id, $0.localizedTip(chinese: !chinese)) }, uniquingKeysWith: { first, _ in first }))
    }

    private var trimmedTitle: String { title.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var canPost: Bool { !trimmedTitle.isEmpty && !writing && !translating }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    preview
                    aiBar
                    field(chinese ? zh("標題") : "Title", count: title.count, limit: 120) {
                        TextField(chinese ? zh("為路線起個名字") : "Name your route", text: $title, axis: .vertical)
                            .font(.title3.weight(.bold))
                            .lineLimit(1...3)
                            .focused($focus, equals: .title)
                    }
                    field(chinese ? zh("內文") : "Caption", count: caption.count, limit: 2000) {
                        TextField(chinese ? zh("這條路線適合誰？有甚麼亮點？") : "Who is it for, and what's the highlight?", text: $caption, axis: .vertical)
                            .font(.body)
                            .lineLimit(3...10)
                            .focused($focus, equals: .caption)
                    }
                    tagEditor
                    tipEditor
                    Text(chinese
                         ? zh("所有人都會在主頁看到這篇貼文。請保持友善，不要加入個人資料、電話或連結；連結和電話號碼會被自動移除。")
                         : "Everyone on OpenTrace will see this post on Home. Keep it friendly, with no personal details. Links and phone numbers are removed automatically.")
                        .font(.footnote)
                        .foregroundStyle(Theme.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(.horizontal, 20)
                .padding(.top, 8)
                .padding(.bottom, 32)
                .disabled(writing)
            }
            .scrollDismissesKeyboard(.interactively)
            .background(Theme.surface)
            .navigationTitle(chinese ? zh("發佈到社群") : "Post to community")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(chinese ? zh("取消") : "Cancel", action: onCancel)
                }
                ToolbarItem(placement: .confirmationAction) {
                    if translating {
                        ProgressView().controlSize(.small)
                    } else {
                        Button(chinese ? zh("發佈") : "Post", action: post)
                            .fontWeight(.semibold)
                            .disabled(!canPost)
                    }
                }
            }
            .onChange(of: title) { _, _ in if focus != nil { touched = true } }
            .onChange(of: caption) { _, _ in if focus != nil { touched = true } }
            .task { await write(replacing: false) }
            .alert(
                chinese ? zh("發佈到社群？") : "Post to community?",
                isPresented: $askingGuidelines
            ) {
                Button(chinese ? zh("取消") : "Cancel", role: .cancel) {}
                Button(chinese ? zh("同意並發佈") : "Agree and post") {
                    accepted = true
                    finish()
                }
            } message: {
                Text(chinese
                     ? zh("所有人都會在主頁看到這條路線。請保持友善，不要加入個人資料、電話或連結。需要檢查的貼文會先進入審核。")
                     : "Everyone on OpenTrace will see this route on Home. Keep it friendly, with no personal details, phone numbers or links. Posts that need a check go to review first.")
            }
        }
        .tint(Theme.textPrimary)
    }

    // MARK: Parts

    private var preview: some View {
        HStack(spacing: 12) {
            RouteMapImage(id: plan.id.uuidString, points: RouteText.points(plan), modes: plan.legs.map(\.mode))
                .frame(width: 84, height: 84)
                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            VStack(alignment: .leading, spacing: 4) {
                Text(RouteText.routeLine(plan, chinese: chinese))
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Theme.textPrimary)
                    .lineLimit(3)
                Text("\(RouteText.stopsCount(plan, chinese: chinese)) · \(RouteText.meta(plan, chinese: chinese))")
                    .font(.footnote)
                    .foregroundStyle(Theme.textSecondary)
            }
            Spacer(minLength: 0)
        }
    }

    private var aiBar: some View {
        HStack(spacing: 10) {
            Image(systemName: "sparkles")
                .font(.body.weight(.semibold))
                .symbolEffect(.pulse, isActive: writing)
            VStack(alignment: .leading, spacing: 2) {
                Text(writing
                     ? (chinese ? zh("AI 正在撰寫貼文…") : "AI is writing your post…")
                     : (chinese ? zh("AI 已幫你寫好，可隨意修改") : "AI drafted this. Edit anything you like."))
                    .font(.subheadline.weight(.semibold))
                if let aiNote {
                    Text(aiNote)
                        .font(.footnote)
                        .foregroundStyle(Theme.textSecondary)
                }
            }
            Spacer(minLength: 8)
            if writing {
                ProgressView().controlSize(.small)
            } else {
                Button {
                    UIImpactFeedbackGenerator(style: .light).impactOccurred()
                    Task { await write(replacing: true) }
                } label: {
                    Text(chinese ? zh("重寫") : "Rewrite")
                        .font(.footnote.weight(.semibold))
                        .padding(.horizontal, 12)
                        .frame(height: 30)
                        .background(Theme.surface, in: Capsule())
                }
                .buttonStyle(.plain)
            }
        }
        .foregroundStyle(Theme.textPrimary)
        .padding(12)
        .background(Theme.brandSubtle, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    private func field<Content: View>(_ label: String, count: Int, limit: Int, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(label)
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(Theme.textPrimary)
                Spacer()
                Text("\(count)/\(limit)")
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(count > limit ? Theme.danger : Theme.textSecondary)
            }
            content()
                .padding(12)
                .background(Theme.fill.opacity(0.6), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        }
    }

    private var tagEditor: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(chinese ? zh("標籤") : "Tags")
                .font(.subheadline.weight(.bold))
                .foregroundStyle(Theme.textPrimary)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(tags, id: \.self) { tag in
                        Button {
                            tags.removeAll { $0 == tag }
                        } label: {
                            HStack(spacing: 4) {
                                Text("#\(tag)")
                                Image(systemName: "xmark").font(.caption2.weight(.bold))
                            }
                            .font(.footnote.weight(.medium))
                            .foregroundStyle(Theme.textPrimary)
                            .padding(.horizontal, 14)
                            .frame(height: 32)
                            .background(Theme.fill, in: Capsule())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(chinese ? zh("移除標籤 \(tag)") : "Remove tag \(tag)")
                    }
                    if tags.count < 6 {
                        TextField(chinese ? zh("加標籤") : "Add tag", text: $newTag)
                            .font(.footnote)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .submitLabel(.done)
                            .focused($focus, equals: .tag)
                            .onSubmit(addTag)
                            .padding(.horizontal, 12)
                            .frame(width: 110, height: 32)
                            .background(Theme.fill.opacity(0.6), in: Capsule())
                    }
                }
            }
        }
    }

    private var tipEditor: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(chinese ? zh("每站小貼士") : "Tips for each stop")
                .font(.subheadline.weight(.bold))
                .foregroundStyle(Theme.textPrimary)
            ForEach(Array(plan.stops.enumerated()), id: \.element.id) { index, stop in
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 8) {
                        Text("\(index + 1)")
                            .font(.caption.weight(.bold).monospacedDigit())
                            .foregroundStyle(Theme.onBrand)
                            .frame(width: 22, height: 22)
                            .background(Theme.brand, in: Circle())
                        Text(RouteText.stopName(stop, chinese: chinese))
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(Theme.textPrimary)
                            .lineLimit(1)
                    }
                    TextField(chinese ? zh("例如：最佳時間、必點、出口") : "e.g. best time, what to order, which exit", text: tipBinding(stop.id), axis: .vertical)
                        .font(.subheadline)
                        .lineLimit(1...4)
                        .focused($focus, equals: .tip(stop.id))
                        .padding(12)
                        .background(Theme.fill.opacity(0.6), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                }
            }
        }
    }

    private func tipBinding(_ id: String) -> Binding<String> {
        Binding(
            get: { tips[id] ?? "" },
            set: {
                tips[id] = $0
                touched = true
            }
        )
    }

    // MARK: Actions

    private func addTag() {
        let tag = newTag.trimmingCharacters(in: CharacterSet(charactersIn: "# ").union(.whitespacesAndNewlines)).lowercased()
        newTag = ""
        guard !tag.isEmpty, !tags.contains(tag), tags.count < 6 else { return }
        tags.append(String(tag.prefix(24)))
    }

    private func write(replacing: Bool) async {
        guard !writing else { return }
        writing = true
        aiNote = nil
        let configuration = AppConfiguration.load()
        let draft = await DeepSeekPlanner(apiKey: configuration.deepSeekAPIKey, model: configuration.deepSeekModel)
            .writePost(for: plan, chinese: chinese)
        writing = false
        guard let draft else {
            aiNote = chinese ? zh("AI 暫時未能撰寫，你可以自己填寫。") : "The AI couldn't write just now. You can fill it in yourself."
            return
        }
        guard replacing || !touched else { return }
        withAnimation(.easeOut(duration: 0.2)) {
            if chinese {
                title = zh(draft.titleZh)
                caption = zh(draft.captionZh)
                pairedTitle = draft.title
                pairedCaption = draft.caption
                for (id, tip) in draft.tipsZh { tips[id] = zh(tip) }
                for (id, tip) in draft.tips { pairedTips[id] = tip }
            } else {
                title = draft.title
                caption = draft.caption
                pairedTitle = draft.titleZh
                pairedCaption = draft.captionZh
                for (id, tip) in draft.tips { tips[id] = tip }
                for (id, tip) in draft.tipsZh { pairedTips[id] = tip }
            }
            tags = draft.tags
        }
        touched = false
    }

    private func post() {
        focus = nil
        if accepted { startFinish() } else { askingGuidelines = true }
    }

    private func startFinish() {
        guard !translating else { return }
        let currentTitle = String(trimmedTitle.prefix(120))
        let currentCaption = String(caption.trimmingCharacters(in: .whitespacesAndNewlines).prefix(2000))
        let cleanedTips = Dictionary(uniqueKeysWithValues: plan.stops.map { stop in
            (stop.id, (tips[stop.id] ?? "").trimmingCharacters(in: .whitespacesAndNewlines))
        })
        let needsTranslation = touched
            || pairedTitle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            || pairedTitle == currentTitle
        guard needsTranslation else {
            commit(
                currentTitle: currentTitle,
                currentCaption: currentCaption,
                currentTips: cleanedTips,
                otherTitle: pairedTitle,
                otherCaption: pairedCaption,
                otherTips: pairedTips
            )
            return
        }
        translating = true
        Task {
            defer { translating = false }
            let configuration = AppConfiguration.load()
            let planner = DeepSeekPlanner(apiKey: configuration.deepSeekAPIKey, model: configuration.deepSeekModel)
            let translated = await planner.translatePost(
                title: currentTitle,
                caption: currentCaption,
                tips: cleanedTips,
                toChinese: !chinese
            )
            commit(
                currentTitle: currentTitle,
                currentCaption: currentCaption,
                currentTips: cleanedTips,
                otherTitle: translated?.title ?? pairedTitle,
                otherCaption: translated?.caption ?? pairedCaption,
                otherTips: translated?.tips ?? pairedTips
            )
        }
    }

    private func commit(
        currentTitle: String,
        currentCaption: String,
        currentTips: [String: String],
        otherTitle: String,
        otherCaption: String,
        otherTips: [String: String]
    ) {
        var edited = plan
        let cleanOtherTitle = String(otherTitle.trimmingCharacters(in: .whitespacesAndNewlines).prefix(120))
        let cleanOtherCaption = String(otherCaption.trimmingCharacters(in: .whitespacesAndNewlines).prefix(2000))
        if chinese {
            edited.title = cleanOtherTitle.isEmpty ? currentTitle : cleanOtherTitle
            edited.titleZh = ChineseScript.traditional(currentTitle)
            edited.summary = cleanOtherCaption.isEmpty ? currentCaption : cleanOtherCaption
            edited.summaryZh = ChineseScript.traditional(currentCaption)
        } else {
            edited.title = currentTitle
            edited.titleZh = cleanOtherTitle.isEmpty ? nil : ChineseScript.traditional(cleanOtherTitle)
            edited.summary = currentCaption
            edited.summaryZh = cleanOtherCaption.isEmpty ? nil : ChineseScript.traditional(cleanOtherCaption)
        }
        edited.stops = plan.stops.map { stop in
            var stop = stop
            let primaryTip = currentTips[stop.id] ?? ""
            let secondaryTip = (otherTips[stop.id] ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            if chinese {
                stop.tip = secondaryTip.isEmpty ? primaryTip : secondaryTip
                stop.tipZh = primaryTip.isEmpty ? nil : ChineseScript.traditional(primaryTip)
            } else {
                stop.tip = primaryTip
                stop.tipZh = secondaryTip.isEmpty ? nil : ChineseScript.traditional(secondaryTip)
            }
            return stop
        }
        UINotificationFeedbackGenerator().notificationOccurred(.success)
        onPost(edited, tags)
    }

    private func finish() {
        startFinish()
    }
}

/// Dark banner with the result of an upload.
struct UploadToast: View {
    var text: String

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "checkmark.circle.fill")
            Text(text)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .font(.subheadline.weight(.medium))
        .foregroundStyle(.white)
        .padding(14)
        .background(Color(white: 0.12), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .shadow(color: .black.opacity(0.2), radius: 10, y: 4)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.updatesFrequently)
    }
}

extension ContentStore.UploadOutcome {
    func message(chinese: Bool) -> String {
        switch self {
        case .live:
            chinese ? zh("已發佈！大家現在可以在主頁看到你的路線。") : "Posted! Everyone can now see your route on Home."
        case .review:
            chinese ? zh("已發佈，審核後會在主頁顯示。") : "Posted. It shows on Home once it's been reviewed."
        case .failed(let text):
            text
        }
    }
}
