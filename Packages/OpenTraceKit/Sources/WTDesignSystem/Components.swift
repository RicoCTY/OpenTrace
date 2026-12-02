import SwiftUI

public enum PanelDetent: String, CaseIterable, Sendable {
    case peek, half, full
}

public struct BottomPanel<Content: View>: View {
    @Binding var detent: PanelDetent
    /// When set, only the handle resizes the sheet, so the content can scroll.
    var dragOnlyHandle: Bool
    /// The parent moves the sheet with the finger and snaps it itself.
    var ownsDrag: Bool
    var onHandleTap: (() -> Void)?
    @ViewBuilder var content: () -> Content
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    public init(detent: Binding<PanelDetent>, dragOnlyHandle: Bool = false, ownsDrag: Bool = false, onHandleTap: (() -> Void)? = nil, @ViewBuilder content: @escaping () -> Content) {
        _detent = detent
        self.dragOnlyHandle = dragOnlyHandle
        self.ownsDrag = ownsDrag
        self.onHandleTap = onHandleTap
        self.content = content
    }
    public var body: some View {
        VStack(spacing: 8) {
            Capsule().fill(Theme.separator).frame(width: 36, height: 5)
                .frame(maxWidth: .infinity)
                .frame(height: 28)
                .contentShape(Rectangle())
                .onTapGesture { onHandleTap?() }
                .gesture(resizeDrag, isEnabled: !ownsDrag)
                .accessibilityHidden(true)
            content()
        }
        .padding(.horizontal, 16)
        .padding(.bottom, 12)
        .frame(maxWidth: .infinity, alignment: .top)
        .background(Theme.surface)
        .clipShape(UnevenRoundedRectangle(topLeadingRadius: 20, topTrailingRadius: 20))
        .background(alignment: .bottom) {
            Theme.surface
                .frame(height: 80)
                .offset(y: 80)
                .allowsHitTesting(false)
        }
        .shadow(color: Theme.cardShadow, radius: 18, y: -4)
        .gesture(resizeDrag, isEnabled: !ownsDrag && !dragOnlyHandle)
        .accessibilityAdjustableAction { direction in
            detent = direction == .increment ? step(up: true) : step(up: false)
        }
        .accessibilityLabel("Panel")
        .accessibilityValue(detent.rawValue)
    }

    private var resizeDrag: some Gesture {
        DragGesture(minimumDistance: 12).onEnded { value in
            let next: PanelDetent = value.translation.height < -30 ? step(up: true) : step(up: false)
            if reduceMotion { detent = next } else { withAnimation(Motion.spring) { detent = next } }
        }
    }
    private func step(up: Bool) -> PanelDetent {
        switch (detent, up) {
        case (.peek, true): .half
        case (.half, true): .full
        case (.full, false): .half
        case (.half, false): .peek
        default: detent
        }
    }
}

public struct EmptyState: View {
    let title: String
    var message: String
    var symbol: String?
    var actionTitle: String?
    var action: (() -> Void)?
    public init(_ title: String, message: String = "", symbol: String? = nil, actionTitle: String? = nil, action: (() -> Void)? = nil) {
        self.title = title
        self.message = message
        self.symbol = symbol
        self.actionTitle = actionTitle
        self.action = action
    }
    public var body: some View {
        VStack(spacing: 12) {
            if let symbol {
                Image(systemName: symbol)
                    .font(.system(size: 26, weight: .regular))
                    .foregroundStyle(Theme.textPrimary)
                    .frame(width: 68, height: 68)
                    .background(Theme.fill, in: Circle())
                    .padding(.bottom, 4)
                    .accessibilityHidden(true)
            }
            Text(title)
                .font(.title3.weight(.bold))
                .foregroundStyle(Theme.textPrimary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
            if !message.isEmpty {
                Text(message)
                    .font(.subheadline)
                    .foregroundStyle(Theme.textSecondary)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if let actionTitle, let action {
                InkButton(actionTitle, size: .compact, fullWidth: false, action: action)
                    .padding(.top, 8)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.horizontal, 36)
        .padding(.vertical, 48)
    }
}
