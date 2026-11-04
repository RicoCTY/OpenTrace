import SwiftUI
import UIKit
import WTCore
import WTDesignSystem

struct FeatureDrawer: View {
    var selected: AppPage
    var conversations: [ChatRecord]
    var activeConversationID: UUID?
    var drawerOpen: Bool
    var profileName: String
    var onNewPlan: () -> Void
    var onSelect: (AppPage) -> Void
    var onOpenConversation: (ChatRecord) -> Void
    var onPinConversation: (ChatRecord) -> Void
    var onDeleteConversation: (ChatRecord) -> Void
    var onClose: () -> Void

    @Environment(\.locale) private var locale
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var menuID: UUID?
    @State private var pendingDelete: ChatRecord?

    private var asksInChinese: Bool {
        locale.language.languageCode == .chinese
    }

    private var pinnedConversations: [ChatRecord] {
        conversations.filter(\.pinned)
    }

    private var recentConversations: [ChatRecord] {
        conversations.filter { !$0.pinned }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
            actions
                .padding(.top, 18)
            if conversations.isEmpty {
                Spacer(minLength: 0)
            } else {
                conversationList
            }
            profile
        }
        .padding(.bottom, 12)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(Theme.surface)
        .overlayPreferenceValue(ConversationMenuAnchor.self) { anchor in
            menuOverlay(anchor)
                .animation(reduceMotion ? nil : .easeOut(duration: 0.16), value: menuID)
        }
        .onChange(of: drawerOpen) { _, open in
            if !open { menuID = nil }
        }
        .alert(
            Text(asksInChinese ? "刪除對話？" : "Delete conversation?"),
            isPresented: deleteWarningPresented,
            presenting: pendingDelete
        ) { record in
            Button(asksInChinese ? "取消" : "Cancel", role: .cancel) {}
            Button(asksInChinese ? "刪除" : "Delete", role: .destructive) {
                onDeleteConversation(record)
            }
        } message: { record in
            Text(deleteWarning(for: record))
        }
    }

    private var deleteWarningPresented: Binding<Bool> {
        Binding(
            get: { pendingDelete != nil },
            set: { if !$0 { pendingDelete = nil } }
        )
    }

    private var header: some View {
        HStack(alignment: .center) {
            Text("OpenTrace")
                .font(.title2.bold())
                .foregroundStyle(Theme.textPrimary)
            Spacer(minLength: 8)
            menuButton(label: asksInChinese ? "關閉選單" : "Close menu", action: onClose)
        }
        .padding(.horizontal, 20)
        .padding(.top, 8)
    }

    private var actions: some View {
        VStack(alignment: .leading, spacing: 2) {
            actionRow(symbol: "bubble.left", title: asksInChinese ? "新對話" : "New plan", selected: false, action: onNewPlan)
            actionRow(symbol: "map", title: asksInChinese ? "探索" : "Explore", selected: selected == .explore) { onSelect(.explore) }
            actionRow(symbol: "point.topleft.down.to.point.bottomright.curvepath", title: asksInChinese ? "路線" : "Routes", selected: selected == .routes) { onSelect(.routes) }
        }
        .padding(.horizontal, 12)
    }

    private var conversationList: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 2) {
                if !pinnedConversations.isEmpty {
                    sectionTitle(asksInChinese ? "置頂" : "Pinned")
                        .padding(.top, 16)
                        .padding(.bottom, 8)
                    ForEach(pinnedConversations) { record in
                        conversationRow(record)
                    }
                }
                if !recentConversations.isEmpty {
                    sectionTitle(asksInChinese ? "最近" : "Recent")
                        .padding(.top, 16)
                        .padding(.bottom, 8)
                    ForEach(recentConversations) { record in
                        conversationRow(record)
                    }
                }
            }
            .padding(.horizontal, 12)
            .padding(.bottom, 8)
        }
        .scrollBounceBehavior(.basedOnSize)
        .frame(maxHeight: .infinity)
        .geometryGroup()
        .onScrollPhaseChange { _, phase in
            if phase != .idle, menuID != nil { menuID = nil }
        }
    }

    private var profile: some View {
        Button {
            dismissConversationMenu()
            onSelect(.account)
        } label: {
            HStack(spacing: 10) {
                Image(systemName: "person.fill")
                    .font(.body.weight(.semibold))
                    .foregroundStyle(Theme.brand)
                    .frame(width: 36, height: 36)
                    .background(Theme.brandSubtle, in: Circle())
                Text(shownName)
                    .font(.body.weight(.semibold))
                    .foregroundStyle(Theme.textPrimary)
                Image(systemName: "chevron.right")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(Theme.textSecondary)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(shownName)
        .accessibilityHint(asksInChinese ? "打開帳戶" : "Opens account")
    }

    private var shownName: String {
        if asksInChinese, profileName == "Guest" { return "訪客" }
        return profileName
    }

    private func conversationRow(_ record: ChatRecord) -> some View {
        let active = record.id == activeConversationID
        let pinTitle = record.pinned
            ? (asksInChinese ? "取消置頂" : "Unpin")
            : (asksInChinese ? "置頂" : "Pin")
        let deleteTitle = asksInChinese ? "刪除對話" : "Delete Conversation"
        return HStack(spacing: 12) {
            Image(systemName: "bubble.left")
                .font(.caption.weight(.semibold))
                .foregroundStyle(Theme.brand)
                .frame(width: 28, height: 28)
                .background(Theme.brandSubtle, in: Circle())
            Text(record.title)
                .font(.body)
                .foregroundStyle(Theme.textPrimary)
                .lineLimit(1)
            Spacer(minLength: 0)
            if record.pinned {
                Image(systemName: "pin.fill")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Theme.textSecondary)
            }
        }
        .padding(.horizontal, 10)
        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
        .background {
            if active || menuID == record.id {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(active ? Theme.brandSubtle : Color.primary.opacity(0.06))
            }
        }
        .contentShape(Rectangle())
        .overlay {
            ConversationPressCatcher(
                onTap: { open(record) },
                onLongPress: { presentMenu(record) }
            )
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .contentShape(Rectangle())
        }
        .anchorPreference(key: ConversationMenuAnchor.self, value: .bounds) { anchor in
            menuID == record.id ? anchor : nil
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(record.title)
        .accessibilityAddTraits(.isButton)
        .accessibilityValue(record.pinned ? (asksInChinese ? "已置頂" : "Pinned") : "")
        .accessibilityHint(asksInChinese ? "長按可以置頂或刪除對話" : "Long press to pin or delete")
        .accessibilityAction { open(record) }
        .accessibilityAction(named: Text(pinTitle)) { onPinConversation(record) }
        .accessibilityAction(named: Text(deleteTitle)) { requestDelete(record) }
    }

    @ViewBuilder
    private func menuOverlay(_ anchor: Anchor<CGRect>?) -> some View {
        if let menuID, let record = conversations.first(where: { $0.id == menuID }) {
            GeometryReader { proxy in
                ZStack(alignment: .topLeading) {
                    Color.primary.opacity(0.05)
                        .contentShape(Rectangle())
                        .onTapGesture { self.menuID = nil }
                        .simultaneousGesture(
                            DragGesture(minimumDistance: 8).onChanged { _ in
                                self.menuID = nil
                            }
                        )
                        .accessibilityLabel(asksInChinese ? "關閉對話選項" : "Close conversation options")
                        .accessibilityAddTraits(.isButton)
                        .accessibilityAction(.escape) { self.menuID = nil }
                    if let anchor {
                        let width: CGFloat = 248
                        let height: CGFloat = 93
                        let frame = proxy[anchor]
                        let leading = max(12, min(frame.maxX - width, proxy.size.width - width - 12))
                        let fitsBelow = frame.maxY + 8 + height + 12 <= proxy.size.height
                        let top = fitsBelow ? frame.maxY + 8 : max(8, frame.minY - 8 - height)
                        conversationMenu(record)
                            .frame(width: width)
                            .offset(x: leading, y: top)
                            .id(record.id)
                            .transition(reduceMotion ? .opacity : .opacity.combined(with: .scale(scale: 0.96, anchor: .topTrailing)))
                    }
                }
            }
        }
    }

    private func conversationMenu(_ record: ChatRecord) -> some View {
        let pinned = record.pinned
        return VStack(alignment: .leading, spacing: 0) {
            menuItem(
                title: pinned ? (asksInChinese ? "取消置頂" : "Unpin") : (asksInChinese ? "置頂" : "Pin"),
                symbol: pinned ? "pin.slash" : "pin",
                destructive: false
            ) {
                self.menuID = nil
                onPinConversation(record)
            }
            Rectangle()
                .fill(Theme.separator)
                .frame(height: 1)
                .padding(.horizontal, 12)
            menuItem(
                title: asksInChinese ? "刪除對話" : "Delete Conversation",
                symbol: "trash",
                destructive: true
            ) {
                requestDelete(record)
            }
        }
        .background(Theme.surface, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .stroke(Theme.separator, lineWidth: 1)
        }
        .shadow(color: Color(hex: 0x1B3A6B).opacity(0.16), radius: 18, y: 8)
        .accessibilityElement(children: .contain)
    }

    private func menuItem(title: String, symbol: String, destructive: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 10) {
                Image(systemName: symbol)
                    .font(.body.weight(.medium))
                    .frame(width: 22)
                Text(title)
                    .font(.body.weight(.medium))
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
                Spacer(minLength: 0)
            }
            .foregroundStyle(destructive ? Theme.danger : Theme.textPrimary)
            .padding(.horizontal, 14)
            .frame(maxWidth: .infinity, minHeight: 46, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(MenuPress())
        .accessibilityLabel(title)
    }

    private func sectionTitle(_ title: String) -> some View {
        Text(title)
            .font(.caption.weight(.semibold))
            .foregroundStyle(Theme.textSecondary)
            .padding(.horizontal, 10)
            .accessibilityAddTraits(.isHeader)
    }

    private func actionRow(symbol: String, title: String, selected: Bool, action: @escaping () -> Void) -> some View {
        Button {
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
            dismissConversationMenu()
            action()
        } label: {
            HStack(spacing: 14) {
                Image(systemName: symbol)
                    .font(.body.weight(.medium))
                    .foregroundStyle(Theme.textPrimary)
                    .frame(width: 24, height: 24)
                Text(title)
                    .font(.body)
                    .foregroundStyle(Theme.textPrimary)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 10)
            .frame(maxWidth: .infinity, minHeight: 48, alignment: .leading)
            .background {
                if selected {
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(Theme.brandSubtle)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private func menuButton(label: String, action: @escaping () -> Void) -> some View {
        Button {
            dismissConversationMenu()
            action()
        } label: {
            Image(systemName: "chevron.right.2")
                .font(.body.weight(.semibold))
                .foregroundStyle(Theme.textPrimary)
                .frame(width: 40, height: 40)
                .background(Color.primary.opacity(0.06), in: Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }

    private func open(_ record: ChatRecord) {
        menuID = nil
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        onOpenConversation(record)
    }

    private func requestDelete(_ record: ChatRecord) {
        menuID = nil
        pendingDelete = record
        UINotificationFeedbackGenerator().notificationOccurred(.warning)
    }

    private func deleteWarning(for record: ChatRecord) -> String {
        if asksInChinese {
            return "「\(record.title)」會被刪走，刪除之後冇得復原。"
        }
        return "“\(record.title)” will be removed. This can't be undone."
    }

    private func presentMenu(_ record: ChatRecord) {
        guard menuID != record.id else { return }
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
        menuID = record.id
    }

    private func dismissConversationMenu() {
        menuID = nil
    }
}

private struct ConversationMenuAnchor: PreferenceKey {
    static var defaultValue: Anchor<CGRect>? { nil }
    static func reduce(value: inout Anchor<CGRect>?, nextValue: () -> Anchor<CGRect>?) {
        if let next = nextValue() { value = next }
    }
}

private struct MenuPress: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .background(configuration.isPressed ? Color.primary.opacity(0.06) : Color.clear)
    }
}

private struct ConversationPressCatcher: UIViewRepresentable {
    var onTap: () -> Void
    var onLongPress: () -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(onTap: onTap, onLongPress: onLongPress)
    }

    func makeUIView(context: Context) -> ConversationPressView {
        let view = ConversationPressView()
        view.coordinator = context.coordinator
        return view
    }

    func updateUIView(_ uiView: ConversationPressView, context: Context) {
        context.coordinator.onTap = onTap
        context.coordinator.onLongPress = onLongPress
        uiView.coordinator = context.coordinator
    }

    final class Coordinator {
        var onTap: () -> Void
        var onLongPress: () -> Void

        init(onTap: @escaping () -> Void, onLongPress: @escaping () -> Void) {
            self.onTap = onTap
            self.onLongPress = onLongPress
        }
    }
}

private final class ConversationPressView: UIView, UIGestureRecognizerDelegate {
    var coordinator: ConversationPressCatcher.Coordinator?
    private var ignoreTapUntil = Date.distantPast

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .clear
        isAccessibilityElement = false
        accessibilityElementsHidden = true
        let tap = UITapGestureRecognizer(target: self, action: #selector(tapped))
        let press = UILongPressGestureRecognizer(target: self, action: #selector(held(_:)))
        press.minimumPressDuration = 0.42
        press.allowableMovement = 12
        press.cancelsTouchesInView = false
        press.delegate = self
        tap.cancelsTouchesInView = false
        tap.delegate = self
        addGestureRecognizer(tap)
        addGestureRecognizer(press)
    }

    required init?(coder: NSCoder) { nil }

    @objc private func tapped() {
        guard Date() > ignoreTapUntil else { return }
        let action = coordinator?.onTap
        DispatchQueue.main.async { action?() }
    }

    @objc private func held(_ gesture: UILongPressGestureRecognizer) {
        guard gesture.state == .began else { return }
        ignoreTapUntil = Date().addingTimeInterval(0.6)
        let action = coordinator?.onLongPress
        DispatchQueue.main.async { action?() }
    }

    func gestureRecognizer(
        _ gestureRecognizer: UIGestureRecognizer,
        shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer
    ) -> Bool {
        otherGestureRecognizer is UIPanGestureRecognizer
    }
}

enum AppPage: Hashable {
    case home, explore, routes, account
}
