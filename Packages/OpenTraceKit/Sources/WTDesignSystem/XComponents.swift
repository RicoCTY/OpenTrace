import SwiftUI
import UIKit
import WTCore

public struct XPress: ButtonStyle {
    public init() {}
    public func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .opacity(configuration.isPressed ? 0.62 : 1)
            .scaleEffect(configuration.isPressed ? 0.98 : 1)
            .animation(.easeOut(duration: 0.15), value: configuration.isPressed)
    }
}

/// X's default avatar: grey circle with a head-and-shoulders silhouette, or a tinted initial for other people.
public struct XAvatar: View {
    var size: CGFloat
    var initial: String?
    var tint: Color?
    var photo: UIImage?
    var photoURL: URL?

    private static let fill = Color(uiColor: Theme.uiColor(light: 0xCFD9DE, dark: 0x333639))
    private static let glyph = Color(uiColor: Theme.uiColor(light: 0x8B98A5, dark: 0x71767B))

    public init(size: CGFloat = 32, initial: String? = nil, tint: Color? = nil, photo: UIImage? = nil, photoURL: URL? = nil) {
        self.size = size
        self.initial = initial
        self.tint = tint
        self.photo = photo
        self.photoURL = photoURL
    }

    public var body: some View {
        ZStack {
            if let photo {
                Image(uiImage: photo)
                    .resizable()
                    .scaledToFill()
            } else if let photoURL {
                AsyncImage(url: photoURL) { phase in
                    if let image = phase.image {
                        image.resizable().scaledToFill()
                    } else {
                        placeholder
                    }
                }
            } else {
                placeholder
            }
        }
        .frame(width: size, height: size)
        .clipShape(Circle())
        .accessibilityHidden(true)
    }

    private var placeholder: some View {
        ZStack {
            Circle().fill(tint ?? Self.fill)
            if let initial, !initial.isEmpty {
                Text(initial.prefix(1).uppercased())
                    .font(.system(size: size * 0.42, weight: .bold, design: .rounded))
                    .foregroundStyle(.white)
            } else {
                Image(systemName: "person.fill")
                    .resizable()
                    .scaledToFit()
                    .frame(width: size * 0.62)
                    .foregroundStyle(Self.glyph)
                    .offset(y: size * 0.14)
            }
        }
    }
}

/// Root-screen header: leading avatar, centred title or logo, trailing action.
public struct XHeader<Leading: View, Center: View, Trailing: View>: View {
    let leading: Leading
    let center: Center
    let trailing: Trailing

    public init(
        @ViewBuilder leading: () -> Leading,
        @ViewBuilder center: () -> Center,
        @ViewBuilder trailing: () -> Trailing
    ) {
        self.leading = leading()
        self.center = center()
        self.trailing = trailing()
    }

    public var body: some View {
        ZStack {
            HStack(spacing: 4) {
                leading
                Spacer(minLength: 0)
                trailing
            }
            center
        }
        .padding(.horizontal, 10)
        .frame(height: 52)
    }
}

public struct XHeaderTitle: View {
    let title: String
    public init(_ title: String) { self.title = title }
    public var body: some View {
        Text(title)
            .font(.headline.weight(.bold))
            .foregroundStyle(Theme.textPrimary)
            .lineLimit(1)
            .accessibilityAddTraits(.isHeader)
    }
}

/// Equal-width text tabs with a light-blue underline, like X's "For you / Following".
public struct XTopTabs: View {
    let items: [String]
    @Binding var selection: Int
    @Namespace private var underline
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    public init(items: [String], selection: Binding<Int>) {
        self.items = items
        _selection = selection
    }

    public var body: some View {
        HStack(spacing: 0) {
            ForEach(Array(items.enumerated()), id: \.offset) { index, title in
                let selected = index == selection
                Button {
                    guard selection != index else { return }
                    UIImpactFeedbackGenerator(style: .light).impactOccurred()
                    withAnimation(reduceMotion ? nil : .smooth(duration: 0.28)) { selection = index }
                } label: {
                    Text(title)
                        .font(.subheadline.weight(selected ? .bold : .semibold))
                        .foregroundStyle(selected ? Theme.textPrimary : Theme.textSecondary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                        .padding(.vertical, 14)
                        .overlay(alignment: .bottom) {
                            if selected {
                                Rectangle()
                                    .fill(Theme.textPrimary)
                                    .frame(height: 3)
                                    .matchedGeometryEffect(id: "underline", in: underline)
                            }
                        }
                        .frame(maxWidth: .infinity)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(selected ? [.isSelected, .isButton] : .isButton)
            }
        }
        .overlay(alignment: .bottom) { Hairline() }
    }
}

public struct Hairline: View {
    public init() {}
    public var body: some View {
        Rectangle()
            .fill(Theme.separator)
            .frame(height: 1)
            .accessibilityHidden(true)
    }
}

public struct XIconButton: View {
    let symbol: String
    let label: String
    var size: CGFloat
    var action: () -> Void

    public init(_ symbol: String, label: String, size: CGFloat = 20, action: @escaping () -> Void) {
        self.symbol = symbol
        self.label = label
        self.size = size
        self.action = action
    }

    public var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: size, weight: .regular))
                .foregroundStyle(Theme.textPrimary)
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(XPress())
        .accessibilityLabel(label)
    }
}

/// X's solid primary button: black on Day, white on Night.
public struct InkButton: View {
    public enum Size { case large, compact }
    let title: String
    var symbol: String?
    var size: Size
    var fullWidth: Bool
    var isLoading: Bool
    var action: () -> Void

    public init(_ title: String, symbol: String? = nil, size: Size = .large, fullWidth: Bool = true, isLoading: Bool = false, action: @escaping () -> Void) {
        self.title = title
        self.symbol = symbol
        self.size = size
        self.fullWidth = fullWidth
        self.isLoading = isLoading
        self.action = action
    }

    public var body: some View {
        Button(action: action) {
            ZStack {
                HStack(spacing: 6) {
                    if let symbol { Image(systemName: symbol) }
                    Text(title).lineLimit(1)
                }
                .opacity(isLoading ? 0 : 1)
                if isLoading { ProgressView().tint(Theme.onInk) }
            }
            .font(size == .large ? .body.weight(.bold) : .subheadline.weight(.bold))
            .foregroundStyle(Theme.onInk)
            .padding(.horizontal, size == .large ? 24 : 16)
            .frame(maxWidth: fullWidth ? .infinity : nil)
            .frame(height: size == .large ? Theme.buttonHeight : 40)
            .background(Theme.ink, in: RoundedRectangle(cornerRadius: size == .large ? Theme.cornerButton : 10, style: .continuous))
            .contentShape(RoundedRectangle(cornerRadius: Theme.cornerButton, style: .continuous))
        }
        .buttonStyle(XPress())
        .disabled(isLoading)
        .accessibilityLabel(title)
    }
}

public struct OutlineButton: View {
    let title: String
    var symbol: String?
    var fullWidth: Bool
    var action: () -> Void

    public init(_ title: String, symbol: String? = nil, fullWidth: Bool = false, action: @escaping () -> Void) {
        self.title = title
        self.symbol = symbol
        self.fullWidth = fullWidth
        self.action = action
    }

    public var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                if let symbol { Image(systemName: symbol).font(.subheadline.weight(.semibold)) }
                Text(title).font(.subheadline.weight(.bold)).lineLimit(1)
            }
            .foregroundStyle(Theme.textPrimary)
            .padding(.horizontal, 16)
            .frame(maxWidth: fullWidth ? .infinity : nil)
            .frame(height: 40)
            .background(Theme.fill, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            .contentShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        }
        .buttonStyle(XPress())
        .accessibilityLabel(title)
    }
}

/// Filter chip: outlined when idle, filled with soft grey when selected.
public struct XChip: View {
    let title: String
    var symbol: String?
    var selected: Bool
    var action: () -> Void

    public init(_ title: String, symbol: String? = nil, selected: Bool = false, action: @escaping () -> Void) {
        self.title = title
        self.symbol = symbol
        self.selected = selected
        self.action = action
    }

    public var body: some View {
        Button(action: action) {
            HStack(spacing: 5) {
                if let symbol {
                    Image(systemName: symbol).font(.system(size: 12, weight: .medium))
                }
                Text(title).font(.footnote.weight(.medium)).lineLimit(1)
            }
            .foregroundStyle(Theme.textPrimary)
            .padding(.horizontal, 14)
            .frame(height: 32)
            .background(selected ? Theme.fill : .clear, in: Capsule())
            .overlay {
                if !selected {
                    Capsule().strokeBorder(Theme.stroke, lineWidth: 1)
                }
            }
            .contentShape(Capsule())
        }
        .buttonStyle(XPress())
        .accessibilityLabel(title)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

/// The floating light-blue "+" from X's home timeline.
public struct XFab: View {
    let symbol: String
    let label: String
    var action: () -> Void

    public init(symbol: String = "plus", label: String, action: @escaping () -> Void) {
        self.symbol = symbol
        self.label = label
        self.action = action
    }

    public var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 24, weight: .medium))
                .foregroundStyle(Theme.onBrand)
                .frame(width: 56, height: 56)
                .background(Theme.brand, in: Circle())
                .shadow(color: .black.opacity(0.18), radius: 8, y: 4)
        }
        .buttonStyle(XPress())
        .accessibilityLabel(label)
    }
}

public struct FeatureIntroRow: View {
    let symbol: String
    let title: String
    let subtitle: String

    public init(symbol: String, title: String, subtitle: String) {
        self.symbol = symbol
        self.title = title
        self.subtitle = subtitle
    }

    public var body: some View {
        HStack(alignment: .top, spacing: 16) {
            Image(systemName: symbol)
                .font(.system(size: 22, weight: .regular))
                .foregroundStyle(Theme.textPrimary)
                .frame(width: 30, height: 30)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.body.weight(.bold))
                    .foregroundStyle(Theme.textPrimary)
                Text(subtitle)
                    .font(.subheadline)
                    .foregroundStyle(Theme.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
        .accessibilityElement(children: .combine)
    }
}

/// Settings-style row: outline icon, title, grey trailing value and chevron.
public struct XSettingsRow: View {
    let symbol: String?
    let title: String
    var subtitle: String?
    var value: String?
    var showsChevron: Bool
    var tint: Color?
    var action: () -> Void

    public init(_ title: String, symbol: String? = nil, subtitle: String? = nil, value: String? = nil, showsChevron: Bool = true, tint: Color? = nil, action: @escaping () -> Void) {
        self.title = title
        self.symbol = symbol
        self.subtitle = subtitle
        self.value = value
        self.showsChevron = showsChevron
        self.tint = tint
        self.action = action
    }

    public var body: some View {
        Button(action: action) {
            HStack(spacing: 16) {
                if let symbol {
                    Image(systemName: symbol)
                        .font(.system(size: 20, weight: .regular))
                        .foregroundStyle(tint ?? Theme.textPrimary)
                        .frame(width: 28)
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(.body.weight(.medium))
                        .foregroundStyle(tint ?? Theme.textPrimary)
                    if let subtitle {
                        Text(subtitle)
                            .font(.subheadline)
                            .foregroundStyle(Theme.textSecondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                Spacer(minLength: 8)
                if let value {
                    Text(value)
                        .font(.body)
                        .foregroundStyle(Theme.textSecondary)
                        .lineLimit(1)
                }
                if showsChevron {
                    Image(systemName: "chevron.right")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(Theme.textSecondary)
                }
            }
            .padding(.horizontal, 20)
            .frame(maxWidth: .infinity, minHeight: 56, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(XPress())
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
    }
}

public struct XSearchBar: View {
    @Binding var text: String
    let placeholder: String
    var onSubmit: () -> Void

    public init(text: Binding<String>, placeholder: String, onSubmit: @escaping () -> Void = {}) {
        _text = text
        self.placeholder = placeholder
        self.onSubmit = onSubmit
    }

    public var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(Theme.textSecondary)
            TextField(placeholder, text: $text)
                .font(.body)
                .submitLabel(.search)
                .onSubmit(onSubmit)
            if !text.isEmpty {
                Button { text = "" } label: {
                    Image(systemName: "xmark.circle.fill").foregroundStyle(Theme.textSecondary)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Clear")
            }
        }
        .padding(.horizontal, 14)
        .frame(height: 40)
        .background(Theme.fill, in: Capsule())
    }
}

public struct NewBadge: View {
    let text: String
    public init(_ text: String = "New") { self.text = text }
    public var body: some View {
        Text(text)
            .font(.caption.weight(.bold))
            .foregroundStyle(Theme.onBrand)
            .padding(.horizontal, 9)
            .padding(.vertical, 3)
            .background(Theme.brand, in: Capsule())
    }
}

public struct XSectionTitle: View {
    public enum Style { case strong, muted }
    let title: String
    var style: Style

    public init(_ title: String, style: Style = .strong) {
        self.title = title
        self.style = style
    }

    public var body: some View {
        Text(title)
            .font(style == .strong ? .title3.weight(.heavy) : .subheadline.weight(.medium))
            .foregroundStyle(style == .strong ? Theme.textPrimary : Theme.textSecondary)
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityAddTraits(.isHeader)
    }
}

public struct XRadioRow: View {
    let symbol: String
    let title: String
    let selected: Bool
    var action: () -> Void

    public init(symbol: String, title: String, selected: Bool, action: @escaping () -> Void) {
        self.symbol = symbol
        self.title = title
        self.selected = selected
        self.action = action
    }

    public var body: some View {
        Button(action: action) {
            HStack(spacing: 16) {
                Image(systemName: symbol)
                    .font(.system(size: 22))
                    .foregroundStyle(Theme.textPrimary)
                    .frame(width: 30)
                Text(title)
                    .font(.body.weight(.medium))
                    .foregroundStyle(Theme.textPrimary)
                Spacer()
                ZStack {
                    Circle()
                        .stroke(selected ? Theme.textPrimary : Theme.stroke, lineWidth: selected ? 2 : 1.5)
                        .frame(width: 24, height: 24)
                    if selected {
                        Circle().fill(Theme.textPrimary).frame(width: 12, height: 12)
                    }
                }
            }
            .frame(minHeight: 64)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(selected ? [.isSelected, .isButton] : .isButton)
    }
}

/// X's single-choice bottom sheet (title, close button, radio rows, Done).
public struct XOptionSheet<ID: Hashable>: View {
    public struct Option: Identifiable {
        public var id: ID
        public var symbol: String
        public var title: String
        public init(id: ID, symbol: String, title: String) {
            self.id = id
            self.symbol = symbol
            self.title = title
        }
    }

    let title: String
    let options: [Option]
    @Binding var selection: ID
    let doneTitle: String
    let closeLabel: String
    var onDone: () -> Void

    public init(title: String, options: [Option], selection: Binding<ID>, doneTitle: String, closeLabel: String, onDone: @escaping () -> Void) {
        self.title = title
        self.options = options
        _selection = selection
        self.doneTitle = doneTitle
        self.closeLabel = closeLabel
        self.onDone = onDone
    }

    public static func height(for count: Int) -> CGFloat {
        CGFloat(count) * 64 + 190
    }

    public var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text(title)
                    .font(.title3.weight(.bold))
                    .foregroundStyle(Theme.textPrimary)
                    .accessibilityAddTraits(.isHeader)
                Spacer()
                XIconButton("xmark", label: closeLabel, size: 20, action: onDone)
                    .padding(.trailing, -10)
            }
            .padding(.top, 20)
            .padding(.bottom, 8)
            Hairline()
                .padding(.bottom, 8)
            ForEach(options) { option in
                XRadioRow(symbol: option.symbol, title: option.title, selected: option.id == selection) {
                    UISelectionFeedbackGenerator().selectionChanged()
                    selection = option.id
                }
            }
            InkButton(doneTitle, action: onDone)
                .padding(.top, 16)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 24)
        .padding(.bottom, 12)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(Theme.surfaceElevated)
    }
}

/// Grok-style prompt: icon and label in one capsule, with no outline.
public struct SuggestionCard: View {
    let symbol: String
    let title: String
    var busy: Bool
    var action: () -> Void

    public init(symbol: String, title: String, busy: Bool = false, action: @escaping () -> Void) {
        self.symbol = symbol
        self.title = title
        self.busy = busy
        self.action = action
    }

    public var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                ZStack {
                    Image(systemName: symbol)
                        .font(.system(size: 15, weight: .medium))
                        .opacity(busy ? 0 : 1)
                    if busy { ProgressView().controlSize(.small) }
                }
                .frame(width: 18, height: 18)
                Text(title)
                    .font(.subheadline.weight(.medium))
                    .lineLimit(1)
            }
            .foregroundStyle(Theme.textPrimary)
            .padding(.horizontal, 14)
            .frame(height: 40)
            .modifier(CapsuleGlass())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
    }
}

/// Prompt pills. Liquid glass capsules, with no stroke.
private struct CapsuleGlass: ViewModifier {
    func body(content: Content) -> some View {
        if #available(iOS 26, *) {
            content.glassEffect(.regular.interactive(), in: Capsule())
        } else {
            content.background(.regularMaterial, in: Capsule())
        }
    }
}

/// X Chat's welcome layout: heavy title, feature rows, a primary action pinned to the bottom.
public struct XWelcome: View {
    public struct Row: Identifiable {
        public var id: String { symbol + title }
        public var symbol: String
        public var title: String
        public var subtitle: String
        public init(symbol: String, title: String, subtitle: String) {
            self.symbol = symbol
            self.title = title
            self.subtitle = subtitle
        }
    }

    let title: String
    let rows: [Row]
    let primaryTitle: String
    var secondaryTitle: String?
    var onPrimary: () -> Void
    /// Without an action the secondary line is a caption, not a button.
    var onSecondary: (() -> Void)?

    public init(title: String, rows: [Row], primaryTitle: String, secondaryTitle: String? = nil, onPrimary: @escaping () -> Void, onSecondary: (() -> Void)? = nil) {
        self.title = title
        self.rows = rows
        self.primaryTitle = primaryTitle
        self.secondaryTitle = secondaryTitle
        self.onPrimary = onPrimary
        self.onSecondary = onSecondary
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 28) {
                    Text(title)
                        .font(.system(size: 31, weight: .heavy))
                        .foregroundStyle(Theme.textPrimary)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityAddTraits(.isHeader)
                    VStack(alignment: .leading, spacing: 22) {
                        ForEach(rows) { row in
                            FeatureIntroRow(symbol: row.symbol, title: row.title, subtitle: row.subtitle)
                        }
                    }
                }
                .padding(.horizontal, 28)
                .padding(.top, 28)
            }
            .scrollBounceBehavior(.basedOnSize)
            VStack(spacing: 14) {
                InkButton(primaryTitle, action: onPrimary)
                if let secondaryTitle {
                    if let onSecondary {
                        Button(secondaryTitle, action: onSecondary)
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(Theme.textSecondary)
                            .frame(minHeight: 44)
                    } else {
                        Text(secondaryTitle)
                            .font(.footnote)
                            .foregroundStyle(Theme.textSecondary)
                            .multilineTextAlignment(.center)
                            .frame(minHeight: 32)
                    }
                }
            }
            .padding(.horizontal, 24)
            .padding(.bottom, 16)
        }
    }
}

/// A mini map: stops projected into the frame and joined with the route line. Cheap enough for lists.
public struct RouteSketch: View {
    let points: [Coordinate]
    var numbered: Bool
    var compact: Bool

    public init(points: [Coordinate], numbered: Bool = true, compact: Bool = false) {
        self.points = points
        self.numbered = numbered
        self.compact = compact
    }

    public var body: some View {
        GeometryReader { geo in
            let projected = project(in: geo.size)
            ZStack {
                Theme.brandSubtle
                grid(size: geo.size)
                if projected.count >= 2 {
                    Path { path in
                        path.addLines(projected)
                    }
                    .stroke(Theme.surface, style: StrokeStyle(lineWidth: compact ? 5 : 7, lineCap: .round, lineJoin: .round))
                    Path { path in
                        path.addLines(projected)
                    }
                    .stroke(Theme.brand, style: StrokeStyle(lineWidth: compact ? 2.5 : 3.5, lineCap: .round, lineJoin: .round))
                }
                ForEach(Array(projected.enumerated()), id: \.offset) { index, point in
                    marker(index: index)
                        .position(point)
                }
            }
        }
        .clipped()
        .accessibilityHidden(true)
    }

    @ViewBuilder
    private func marker(index: Int) -> some View {
        let side: CGFloat = compact ? 12 : 20
        ZStack {
            Circle().fill(Theme.brand)
            Circle().stroke(Theme.surface, lineWidth: compact ? 1.5 : 2)
            if numbered && !compact {
                Text("\(index + 1)")
                    .font(.system(size: 11, weight: .bold, design: .rounded))
                    .foregroundStyle(Theme.onBrand)
            }
        }
        .frame(width: side, height: side)
    }

    private func grid(size: CGSize) -> some View {
        Path { path in
            let step: CGFloat = compact ? 14 : 24
            var x: CGFloat = step
            while x < size.width {
                path.move(to: CGPoint(x: x, y: 0))
                path.addLine(to: CGPoint(x: x, y: size.height))
                x += step
            }
            var y: CGFloat = step
            while y < size.height {
                path.move(to: CGPoint(x: 0, y: y))
                path.addLine(to: CGPoint(x: size.width, y: y))
                y += step
            }
        }
        .stroke(Theme.brand.opacity(0.08), lineWidth: 1)
    }

    private func project(in size: CGSize) -> [CGPoint] {
        guard let first = points.first else { return [] }
        let inset: CGFloat = compact ? 12 : 22
        guard points.count > 1 else { return [CGPoint(x: size.width / 2, y: size.height / 2)] }
        let cosLat = cos(first.latitude * .pi / 180)
        let xs = points.map { $0.longitude * cosLat }
        let ys = points.map { -$0.latitude }
        let minX = xs.min()!, maxX = xs.max()!, minY = ys.min()!, maxY = ys.max()!
        let spanX = max(maxX - minX, 0.0005)
        let spanY = max(maxY - minY, 0.0005)
        let width = max(1, size.width - inset * 2)
        let height = max(1, size.height - inset * 2)
        let scale = min(width / spanX, height / spanY)
        let offsetX = inset + (width - spanX * scale) / 2
        let offsetY = inset + (height - spanY * scale) / 2
        return zip(xs, ys).map { x, y in
            CGPoint(x: offsetX + (x - minX) * scale, y: offsetY + (y - minY) * scale)
        }
    }
}

public extension View {
    /// Inline centred title with a chevron-only back button, as on X's pushed screens.
    func xNavigation(_ title: String) -> some View {
        navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbarRole(.editor)
            .toolbarBackground(Theme.surface, for: .navigationBar)
            .background(Theme.background.ignoresSafeArea())
    }
}
