import SwiftUI
import WTCore

public struct LargeTitleHeader: View {
    let title: String
    var subtitle: String?
    public init(_ title: String, subtitle: String? = nil) {
        self.title = title
        self.subtitle = subtitle
    }
    public var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.largeTitle.bold()).foregroundStyle(Theme.textPrimary)
            if let subtitle {
                Text(subtitle).font(.subheadline).foregroundStyle(Theme.textSecondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityAddTraits(.isHeader)
    }
}

public struct SectionHeader: View {
    let title: String
    var action: (() -> Void)?
    public init(_ title: String, action: (() -> Void)? = nil) {
        self.title = title
        self.action = action
    }
    public var body: some View {
        HStack {
            Text(title).font(.title2.bold()).foregroundStyle(Theme.textPrimary)
            Spacer()
            if let action {
                Button(action: action) {
                    Image(systemName: "arrow.right")
                        .font(.body.bold())
                        .frame(width: 36, height: 36)
                        .background(Theme.surface, in: Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("See all")
            }
        }
    }
}

public struct CapsuleSearchField: View {
    @Binding var text: String
    var placeholder: String
    var accessory: String?
    var onTap: (() -> Void)?
    var onSubmit: (() -> Void)?
    public init(text: Binding<String>, placeholder: String, accessory: String? = nil, onTap: (() -> Void)? = nil, onSubmit: (() -> Void)? = nil) {
        _text = text
        self.placeholder = placeholder
        self.accessory = accessory
        self.onTap = onTap
        self.onSubmit = onSubmit
    }
    public var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass").foregroundStyle(Theme.textSecondary)
            TextField(placeholder, text: $text)
                .font(.body)
                .disabled(onTap != nil)
                .submitLabel(.search)
                .onSubmit { onSubmit?() }
            if let accessory {
                Text(accessory)
                    .font(.subheadline.weight(.semibold))
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .background(Theme.surface, in: Capsule())
            }
        }
        .padding(.horizontal, 14)
        .frame(minHeight: 44)
        .background(Theme.fill, in: Capsule())
        .contentShape(Capsule())
        .onTapGesture { onTap?() }
        .accessibilityElement(children: .combine)
    }
}

public struct ChipBar: View {
    let items: [String]
    @Binding var selection: String
    public init(items: [String], selection: Binding<String>) {
        self.items = items
        _selection = selection
    }
    public var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(items, id: \.self) { item in
                    XChip(item, selected: item == selection) { selection = item }
                }
            }
            .padding(.horizontal, 2)
        }
    }
}

public struct ActionTile: View {
    let title: String
    let symbol: String
    var badge: String?
    var action: () -> Void
    public init(_ title: String, symbol: String, badge: String? = nil, action: @escaping () -> Void = {}) {
        self.title = title
        self.symbol = symbol
        self.badge = badge
        self.action = action
    }
    public var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Image(systemName: symbol).font(.title3)
                    Spacer()
                    if let badge {
                        Text(badge).font(.caption2.bold()).padding(.horizontal, 8).padding(.vertical, 4)
                            .background(Theme.brand, in: Capsule()).foregroundStyle(Theme.onBrand)
                    }
                }
                Text(title).font(.headline).foregroundStyle(Theme.textPrimary)
            }
            .padding(14)
            .frame(maxWidth: .infinity, minHeight: 88, alignment: .leading)
            .background(Theme.surface, in: RoundedRectangle(cornerRadius: Theme.cornerTile, style: .continuous))
            .softShadow()
        }
        .buttonStyle(.plain)
    }
}

public struct TileGrid: View {
    let tiles: [(String, String)]
    var onSelect: (String) -> Void
    public init(tiles: [(String, String)], onSelect: @escaping (String) -> Void = { _ in }) {
        self.tiles = tiles
        self.onSelect = onSelect
    }
    public var body: some View {
        LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 12) {
            ForEach(tiles, id: \.0) { tile in
                ActionTile(tile.0, symbol: tile.1) { onSelect(tile.0) }
            }
        }
    }
}

public struct ShortcutCircle: View {
    let title: String
    let symbol: String
    var selected: Bool
    var action: () -> Void
    public init(_ title: String, symbol: String, selected: Bool = false, action: @escaping () -> Void = {}) {
        self.title = title
        self.symbol = symbol
        self.selected = selected
        self.action = action
    }
    public var body: some View {
        Button(action: action) {
            VStack(spacing: 8) {
                Image(systemName: symbol)
                    .font(.title3)
                    .frame(width: 64, height: 64)
                    .background(selected ? Theme.brand : Theme.brandSubtle, in: Circle())
                    .foregroundStyle(selected ? Theme.onBrand : Theme.brandText)
                Text(title)
                    .font(.caption)
                    .foregroundStyle(Theme.textPrimary)
                    .lineLimit(2)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: .infinity)
            }
            .frame(maxWidth: .infinity)
        }
        .buttonStyle(.plain)
    }
}

public struct ProgressRing: View {
    var fraction: Double
    var label: String
    public init(fraction: Double, label: String) {
        self.fraction = fraction
        self.label = label
    }
    public var body: some View {
        ZStack {
            Circle().stroke(Theme.surface, lineWidth: 6)
            Circle().trim(from: 0, to: min(1, max(0, fraction)))
                .stroke(Theme.brand, style: StrokeStyle(lineWidth: 6, lineCap: .round))
                .rotationEffect(.degrees(-90))
            Text(label).font(.caption.bold().monospacedDigit()).foregroundStyle(Theme.brandText)
        }
        .frame(width: 56, height: 56)
        .accessibilityLabel("\(label)")
    }
}

public struct PromoCard: View {
    let title: String
    let subtitle: String
    var fraction: Double?
    var symbol: String
    public init(title: String, subtitle: String, fraction: Double? = nil, symbol: String = "figure.walk") {
        self.title = title
        self.subtitle = subtitle
        self.fraction = fraction
        self.symbol = symbol
    }
    public var body: some View {
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(.headline)
                Text(subtitle).font(.subheadline).foregroundStyle(Theme.textSecondary)
            }
            Spacer()
            if let fraction {
                ProgressRing(fraction: fraction, label: "\(Int((fraction * 100).rounded()))%")
            } else {
                Image(systemName: symbol).font(.largeTitle).foregroundStyle(Theme.brandText)
                    .frame(width: 64, height: 64).background(Theme.brandSubtle, in: Circle())
            }
        }
        .padding(16)
        .background(Theme.surface, in: RoundedRectangle(cornerRadius: Theme.cornerTile, style: .continuous))
        .softShadow()
    }
}

public struct ListRow: View {
    let title: String
    var subtitle: String?
    var symbol: String?
    var trailing: String?
    var badge: String?
    var showChevron: Bool
    var action: () -> Void
    public init(_ title: String, subtitle: String? = nil, symbol: String? = nil, trailing: String? = nil, badge: String? = nil, showChevron: Bool = true, action: @escaping () -> Void = {}) {
        self.title = title
        self.subtitle = subtitle
        self.symbol = symbol
        self.trailing = trailing
        self.badge = badge
        self.showChevron = showChevron
        self.action = action
    }
    public var body: some View {
        Button(action: action) {
            HStack(spacing: 12) {
                if let symbol {
                    Image(systemName: symbol).frame(width: 28).foregroundStyle(Theme.textPrimary)
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.headline).foregroundStyle(Theme.textPrimary)
                    if let subtitle { Text(subtitle).font(.subheadline).foregroundStyle(Theme.textSecondary) }
                }
                Spacer()
                if let badge {
                    Text(badge).font(.caption2.bold()).padding(.horizontal, 8).padding(.vertical, 4)
                        .background(Theme.brand, in: Capsule()).foregroundStyle(Theme.onBrand)
                }
                if let trailing {
                    Text(trailing).font(.body.monospacedDigit()).foregroundStyle(Theme.textSecondary)
                }
                if showChevron { Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(Theme.textSecondary) }
            }
            .padding(.vertical, 12)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .overlay(alignment: .bottom) { Rectangle().fill(Theme.separator).frame(height: 0.5).padding(.leading, symbol == nil ? 0 : 40) }
    }
}

public struct PrimaryButton: View {
    let title: String
    var isLoading: Bool = false
    var action: () -> Void
    public init(_ title: String, isLoading: Bool = false, action: @escaping () -> Void) {
        self.title = title
        self.isLoading = isLoading
        self.action = action
    }
    public var body: some View {
        Button(action: action) {
            Group {
                if isLoading { ProgressView().tint(Theme.onBrand) }
                else { Text(title).font(.body.weight(.semibold)) }
            }
            .frame(maxWidth: .infinity)
            .frame(height: Theme.buttonHeight)
            .foregroundStyle(Theme.onBrand)
            .background(Theme.brand, in: Capsule())
        }
        .buttonStyle(XPress())
        .disabled(isLoading)
        .accessibilityLabel(title)
    }
}

public struct SecondaryCapsuleButton: View {
    let title: String
    var action: () -> Void
    public init(_ title: String, action: @escaping () -> Void) {
        self.title = title
        self.action = action
    }
    public var body: some View {
        Button(title, action: action)
            .font(.subheadline.weight(.semibold))
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
            .background(Theme.surface, in: Capsule())
            .foregroundStyle(Theme.textPrimary)
    }
}

public struct CircleIconButton: View {
    let symbol: String
    var label: String
    var action: () -> Void
    public init(symbol: String, label: String, action: @escaping () -> Void) {
        self.symbol = symbol
        self.label = label
        self.action = action
    }
    public var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.body.weight(.semibold))
                .frame(width: 44, height: 44)
                .background(.white, in: Circle())
                .foregroundStyle(.black)
                .shadow(color: .black.opacity(0.12), radius: 6, y: 2)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }
}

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

public struct RouteInputBox: View {
    var start: String
    var end: String
    var onAdd: () -> Void
    public init(start: String, end: String, onAdd: @escaping () -> Void = {}) {
        self.start = start
        self.end = end
        self.onAdd = onAdd
    }
    public var body: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 0) {
                field(symbol: "circle.fill", text: start, tint: Theme.textPrimary)
                Rectangle().fill(Theme.separator).frame(width: 1, height: 16).padding(.leading, 11)
                field(symbol: "square.fill", text: end, tint: Theme.brand)
            }
            .padding(12)
            .overlay(RoundedRectangle(cornerRadius: Theme.cornerTile).stroke(Theme.textPrimary, lineWidth: 1.5))
            Button(action: onAdd) {
                Image(systemName: "plus").font(.title3.bold())
                    .frame(width: 48, height: 48)
                    .background(Theme.surface, in: Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Add stop")
        }
    }
    private func field(symbol: String, text: String, tint: Color) -> some View {
        HStack(spacing: 10) {
            Image(systemName: symbol).font(.caption).foregroundStyle(tint)
            Text(text).font(.body).foregroundStyle(text == "Where to?" ? Theme.textSecondary : Theme.textPrimary)
        }
        .frame(maxWidth: .infinity, minHeight: 36, alignment: .leading)
    }
}

public struct UnreadDot: View {
    public init() {}
    public var body: some View {
        Circle().fill(Theme.brand).frame(width: 8, height: 8).accessibilityLabel("Unread")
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

public struct AttributionFooter: View {
    var text: String
    public init(_ text: String) {
        self.text = text
    }
    public var body: some View {
        Text(text).font(.caption2).foregroundStyle(Theme.textSecondary).frame(maxWidth: .infinity, alignment: .leading)
    }
}

public struct AmenityCard: View {
    let amenity: Amenity
    var onDirections: () -> Void
    var onSave: () -> Void
    var onReport: () -> Void
    public init(_ amenity: Amenity, onDirections: @escaping () -> Void = {}, onSave: @escaping () -> Void = {}, onReport: @escaping () -> Void = {}) {
        self.amenity = amenity
        self.onDirections = onDirections
        self.onSave = onSave
        self.onReport = onReport
    }
    public var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(amenity.bilingualName).font(.headline)
                    Text(meta).font(.subheadline).foregroundStyle(Theme.textSecondary)
                }
                Spacer()
                Button(action: onSave) { Image(systemName: "bookmark") }.accessibilityLabel("Save")
            }
            if let hours = amenity.openingHours {
                Label(hours, systemImage: "clock").font(.subheadline)
            }
            if amenity.accessible == true { Label("Accessible", systemImage: "figure.roll") .font(.subheadline) }
            if amenity.babyChanging == true { Label("Baby changing", systemImage: "figure.and.child.holdinghands").font(.subheadline) }
            if !amenity.addressEn.isEmpty { Text(amenity.addressEn).font(.subheadline).foregroundStyle(Theme.textSecondary) }
            AttributionFooter("Source: \(amenity.sourceName)\(amenity.sourceUpdatedAt.map { " · updated \($0)" } ?? "")")
            HStack {
                Button("Directions", action: onDirections).font(.headline).foregroundStyle(Theme.brandText)
                Spacer()
                Button("Report", action: onReport).font(.subheadline).foregroundStyle(Theme.textSecondary)
            }
        }
        .padding(16)
        .background(Theme.surfaceElevated, in: RoundedRectangle(cornerRadius: Theme.cornerTile, style: .continuous))
        .softShadow()
    }
    private var meta: String {
        let walk = amenity.walkingMinutes.map { "\($0) min walk" } ?? amenity.kind.title
        return [amenity.districtCode, amenity.kind.title, walk].filter { !$0.isEmpty }.joined(separator: " · ")
    }
}

public struct RouteCard: View {
    let route: RouteSummary
    public init(_ route: RouteSummary) { self.route = route }
    public var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Theme.brandSubtle).frame(height: 120)
                .overlay(Image(systemName: "map").font(.largeTitle).foregroundStyle(Theme.brandText))
                .accessibilityHidden(true)
            Text(route.title).font(.headline)
            Text("\(route.authorHandle) · \(route.durationMin) min · \(route.districts.joined(separator: ", "))")
                .font(.subheadline).foregroundStyle(Theme.textSecondary)
            HStack(spacing: 12) {
                Label("\(route.likeCount)", systemImage: "heart")
                Label("\(route.saveCount)", systemImage: "bookmark")
            }
            .font(.caption).foregroundStyle(Theme.textSecondary)
        }
        .padding(12)
        .background(Theme.surface, in: RoundedRectangle(cornerRadius: Theme.cornerTile, style: .continuous))
        .softShadow()
        .accessibilityElement(children: .combine)
    }
}

public struct Badge: View {
    let text: String
    public init(_ text: String) { self.text = text }
    public var body: some View {
        Text(text).font(.caption2.bold()).padding(.horizontal, 8).padding(.vertical, 4)
            .background(Theme.brand, in: Capsule()).foregroundStyle(Theme.onBrand)
    }
}

public struct CatalogueView: View {
    @State private var chip = "All"
    @State private var query = ""
    @State private var detent = PanelDetent.peek
    public init() {}
    public var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                LargeTitleHeader("Catalogue", subtitle: "OpenTrace components")
                CapsuleSearchField(text: $query, placeholder: "Where to explore?", accessory: "2h")
                ChipBar(items: ["All", "Offers", "Updates"], selection: $chip)
                TileGrid(tiles: [("Progress", "map"), ("AI plans", "sparkles"), ("Privacy", "lock"), ("Inbox", "envelope")])
                HStack {
                    ShortcutCircle("Plan a walk", symbol: "point.topleft.down.to.point.bottomright.curvepath")
                    ShortcutCircle("Toilet", symbol: "toilet")
                    ShortcutCircle("Cool down", symbol: "snowflake")
                }
                PromoCard(title: "You've explored 12%", subtitle: "Islands District", fraction: 0.12)
                RouteInputBox(start: "Current location", end: "Where to?")
                ListRow("Settings", subtitle: "Language and privacy", symbol: "gearshape")
                PrimaryButton("Plan my walk") {}
                EmptyState("No routes yet", message: "Published walks will show up here.")
            }
            .padding()
        }
        .background(Theme.background)
    }
}
