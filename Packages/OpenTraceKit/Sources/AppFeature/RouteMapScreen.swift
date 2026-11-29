import MapKit
import SwiftUI
import UIKit
import WTCore
import WTDesignSystem
import WTMap

struct RouteMapScreen: View {
    var isSaved: Bool
    var isMine: Bool
    var upload: SavedRoute.Upload
    var onClose: () -> Void
    var onAsk: (Itinerary) -> Void
    var onSave: (Itinerary) -> Void
    var onUpload: (Itinerary, [String]) async -> ContentStore.UploadOutcome
    var onRemoveFromCommunity: (Itinerary) -> Void
    var onDelete: ((Itinerary) -> Void)?

    @Environment(\.locale) private var locale
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var mapState: MapState
    @State private var cameraToken = 0
    @State private var detent = PanelDetent.half
    @State private var tab = 1
    @State private var focusedStop: String?
    @State private var draft: Itinerary
    /// The line along the streets. Empty until directions arrive, so a straight line never flashes up.
    @State private var roadPath: [CLLocationCoordinate2D] = []
    @State private var uploadRequest: Itinerary?
    @State private var uploading = false
    @State private var confirmingRemoval = false
    @State private var confirmingDelete = false
    @State private var toast: String?
    private let catalog = PlaceCatalog.shared
    private let startTime: Date

    init(
        plan: Itinerary,
        isSaved: Bool = true,
        isMine: Bool = true,
        upload: SavedRoute.Upload = .none,
        onClose: @escaping () -> Void,
        onAsk: @escaping (Itinerary) -> Void = { _ in },
        onSave: @escaping (Itinerary) -> Void = { _ in },
        onUpload: @escaping (Itinerary, [String]) async -> ContentStore.UploadOutcome = { _, _ in .review },
        onRemoveFromCommunity: @escaping (Itinerary) -> Void = { _ in },
        onDelete: ((Itinerary) -> Void)? = nil
    ) {
        _draft = State(initialValue: plan)
        self.isSaved = isSaved
        self.isMine = isMine
        self.upload = upload
        self.onClose = onClose
        self.onAsk = onAsk
        self.onSave = onSave
        self.onUpload = onUpload
        self.onRemoveFromCommunity = onRemoveFromCommunity
        self.onDelete = onDelete
        let coordinates = plan.stops.map { CLLocationCoordinate2D(latitude: $0.latitude, longitude: $0.longitude) }
        _mapState = State(initialValue: MapState(region: Self.region(fitting: coordinates)))
        startTime = Self.nextQuarterHour(after: Date())
    }

    var body: some View {
        ZStack(alignment: .bottom) {
            MapCanvas(
                state: $mapState,
                pins: pins,
                route: roadPath,
                focusToken: cameraToken,
                bottomInset: sheetHeight
            )
            .ignoresSafeArea()

            VStack {
                HStack {
                    GlassIconButton(symbol: "chevron.left", label: chinese ? zh("返回") : "Back", action: onClose)
                    Spacer()
                    if isSaved, isMine, onDelete != nil {
                        GlassIconButton(symbol: "trash", label: chinese ? zh("刪除路線") : "Delete route") {
                            UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                            confirmingDelete = true
                        }
                    }
                }
                .padding(.horizontal, 16)
                .padding(.top, 6)
                Spacer()
            }

            BottomPanel(detent: $detent) {
                ScrollView {
                    details
                        .padding(.bottom, 120)
                }
                .scrollIndicators(.hidden)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            }
            .frame(height: sheetHeight)
            .ignoresSafeArea(edges: .bottom)

            actionBar
        }
        .task(id: roadKey) {
            roadPath = await RoadRoute.path(RouteText.points(plan), modes: plan.legs.map(\.mode))
            guard focusedStop == nil else { return }
            mapState.show(Self.region(fitting: coordinates))
            cameraToken = mapState.focusToken
        }
        .background(Theme.background)
        .overlay(alignment: .top) {
            if let toast {
                UploadToast(text: toast)
                    .padding(.horizontal, 16)
                    .padding(.top, 60)
                    .transition(.move(edge: .top).combined(with: .opacity))
            }
        }
        .animation(reduceMotion ? nil : .smooth(duration: 0.25), value: toast)
        .uploadComposer($uploadRequest, chinese: chinese, onUpload: startUpload)
        .confirmationDialog(
            chinese ? zh("從社群移除這條路線？") : "Remove this route from the community?",
            isPresented: $confirmingRemoval,
            titleVisibility: .visible
        ) {
            Button(chinese ? zh("從社群移除") : "Remove from community", role: .destructive) {
                onRemoveFromCommunity(plan)
            }
            Button(chinese ? zh("取消") : "Cancel", role: .cancel) {}
        } message: {
            Text(chinese ? zh("路線會保留在你的「路線」中，其他人將不再在主頁看到。") : "It stays in your Routes, but other people won't see it on Home.")
        }
        .alert(
            Text(chinese ? zh("刪除這條路線？") : "Delete this route?"),
            isPresented: $confirmingDelete
        ) {
            Button(chinese ? zh("取消") : "Cancel", role: .cancel) {}
            Button(chinese ? zh("刪除") : "Delete", role: .destructive) {
                onDelete?(plan)
            }
        } message: {
            Text(chinese
                ? zh("「\(plan.localizedTitle(chinese: true))」將會從我的路線中移除，刪除後無法復原。")
                : "“\(plan.localizedTitle(chinese: false))” will be removed from My routes. This can't be undone.")
        }
        .onAppear {
            mapState.panelHeight = sheetHeight
            mapState.show(Self.region(fitting: coordinates))
            cameraToken = mapState.focusToken
        }
        .task {
            // The first fit runs while the cover is still sliding up, against a map that isn't full size yet.
            try? await Task.sleep(for: .milliseconds(450))
            guard focusedStop == nil else { return }
            mapState.show(Self.region(fitting: coordinates))
            cameraToken = mapState.focusToken
        }
        .onChange(of: sheetHeight) { _, new in
            mapState.panelHeight = new
        }
    }

    // MARK: Layout

    private var plan: Itinerary { draft }

    private var sheetHeight: CGFloat {
        switch detent {
        case .peek: 300
        case .half: 520
        case .full: 680
        }
    }

    private var chinese: Bool {
        RouteText.usesChinese(plan, localeChinese: locale.prefersChinese)
    }

    private var coordinates: [CLLocationCoordinate2D] {
        plan.stops.map { CLLocationCoordinate2D(latitude: $0.latitude, longitude: $0.longitude) }
    }

    private var roadKey: String {
        zip(plan.stops.map(\.id), plan.legs.map(\.mode) + [""]).map { "\($0)>\($1)" }.joined(separator: ";")
    }

    private var pins: [WTMap.MapPin] {
        plan.stops.enumerated().map { index, stop in
            WTMap.MapPin(
                id: "plan-\(plan.id.uuidString)-\(stop.id)",
                latitude: stop.latitude,
                longitude: stop.longitude,
                title: RouteText.stopName(stop, chinese: chinese),
                symbol: "\(index + 1).circle.fill",
                selected: focusedStop == nil ? index == 0 : focusedStop == stop.id
            )
        }
    }

    private var totalMeters: Int { plan.legs.reduce(0) { $0 + $1.distanceMeters } }

    private var details: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 8) {
                Text(plan.localizedTitle(chinese: chinese))
                    .font(.title2.weight(.heavy))
                    .foregroundStyle(Theme.textPrimary)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityAddTraits(.isHeader)
                HStack(spacing: 14) {
                    Label(RouteText.duration(plan.durationMin, chinese: chinese), systemImage: "clock")
                    if totalMeters > 0 {
                        Label(RouteText.distance(totalMeters, chinese: chinese), systemImage: "figure.walk")
                    }
                    Label(RouteText.stopsCount(plan, chinese: chinese), systemImage: "mappin.and.ellipse")
                }
                .font(.footnote.weight(.medium))
                .foregroundStyle(Theme.textSecondary)
                .labelStyle(TightLabel())
            }
            .padding(.top, 4)
            .padding(.bottom, 4)

            XTopTabs(items: chinese ? [zh("概覽"), zh("站點")] : ["Overview", "Stops"], selection: $tab)
                .padding(.horizontal, -16)

            if tab == 0 { overview.padding(.top, 16) } else { timeline.padding(.top, 16) }
        }
    }

    private var overview: some View {
        let modes = plan.legs.map(\.mode).reduce(into: [String]()) { result, mode in
            if !result.contains(mode) { result.append(mode) }
        }
        let title = plan.localizedTitle(chinese: chinese)
        let summary = plan.localizedSummary(chinese: chinese)
        let notes = plan.localizedSafetyNotes(chinese: chinese)
        return VStack(alignment: .leading, spacing: 12) {
            if !summary.isEmpty, summary != title {
                overviewCard(symbol: "text.alignleft", title: chinese ? zh("這條路線") : "This route", fill: Theme.fill.opacity(0.55)) {
                    Text(summary)
                        .font(.subheadline)
                        .foregroundStyle(Theme.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            if !modes.isEmpty {
                overviewCard(symbol: "point.topleft.down.to.point.bottomright.curvepath", title: chinese ? zh("怎麼去") : "Getting around", fill: Theme.brandSubtle) {
                    HStack(spacing: 8) {
                        ForEach(modes, id: \.self) { mode in
                            Label(RouteText.modeName(mode, chinese: chinese), systemImage: RouteText.modeSymbol(mode))
                                .font(.footnote.weight(.semibold))
                                .foregroundStyle(Theme.textPrimary)
                                .padding(.horizontal, 10)
                                .frame(height: 30)
                                .background(Theme.surface, in: Capsule())
                        }
                    }
                }
            }
            overviewCard(symbol: "list.number", title: chinese ? zh("站點次序") : "The stops", fill: Theme.fill.opacity(0.55)) {
                VStack(alignment: .leading, spacing: 10) {
                    ForEach(Array(plan.stops.enumerated()), id: \.element.id) { index, stop in
                        HStack(spacing: 10) {
                            Text("\(index + 1)")
                                .font(.caption.weight(.bold).monospacedDigit())
                                .foregroundStyle(Theme.onBrand)
                                .frame(width: 22, height: 22)
                                .background(Theme.brand, in: Circle())
                            Text(RouteText.stopName(stop, chinese: chinese))
                                .font(.subheadline)
                                .foregroundStyle(Theme.textPrimary)
                                .lineLimit(1)
                        }
                    }
                }
            }
            if !notes.isEmpty {
                overviewCard(symbol: "exclamationmark.circle", title: chinese ? zh("出發前留意") : "Good to know", fill: Theme.warningFill.opacity(0.12)) {
                    VStack(alignment: .leading, spacing: 8) {
                        ForEach(notes, id: \.self) { note in
                            Text(note)
                                .font(.subheadline)
                                .foregroundStyle(Theme.textSecondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }
            }
        }
    }

    private func overviewCard<Content: View>(symbol: String, title: String, fill: Color, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Label(title, systemImage: symbol)
                .font(.subheadline.weight(.bold))
                .foregroundStyle(Theme.textPrimary)
            content()
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(fill, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    private var timeline: some View {
        let times = schedule
        return VStack(alignment: .leading, spacing: 0) {
            ForEach(Array(plan.stops.enumerated()), id: \.element.id) { index, stop in
                stopRow(index: index, stop: stop, time: times[index], last: index == plan.stops.count - 1)
            }
        }
    }

    private func stopRow(index: Int, stop: ItineraryStop, time: (Date, Date), last: Bool) -> some View {
        let category = catalog.first { $0.id == stop.id }?.category
        return HStack(alignment: .top, spacing: 12) {
            VStack(spacing: 0) {
                Text("\(index + 1)")
                    .font(.subheadline.weight(.bold).monospacedDigit())
                    .foregroundStyle(Theme.onBrand)
                    .frame(width: 28, height: 28)
                    .background(Theme.brand, in: Circle())
                if !last {
                    Rectangle()
                        .fill(Theme.brand.opacity(0.25))
                        .frame(width: 2)
                        .frame(maxHeight: .infinity)
                }
            }
            VStack(alignment: .leading, spacing: 6) {
                Button {
                    focus(stop)
                } label: {
                    VStack(alignment: .leading, spacing: 6) {
                        PlacePhoto(
                            key: "stop-\(stop.id)",
                            name: stop.nameEn,
                            latitude: stop.latitude,
                            longitude: stop.longitude,
                            known: catalog.first { $0.id == stop.id }?.photo
                        )
                        .frame(height: 120)
                        .frame(maxWidth: .infinity)
                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                        if let category {
                            CategoryLabel(
                                title: CatalogCategory.title(category, chinese: chinese),
                                symbol: CatalogCategory.symbol(category),
                                tint: CatalogCategory.tint(category)
                            )
                        }
                        Text(RouteText.stopName(stop, chinese: chinese))
                            .font(.body.weight(.bold))
                            .foregroundStyle(Theme.textPrimary)
                            .multilineTextAlignment(.leading)
                            .fixedSize(horizontal: false, vertical: true)
                        VStack(alignment: .leading, spacing: 4) {
                            Text("\(Self.clock.string(from: time.0)) – \(Self.clock.string(from: time.1))")
                                .font(.subheadline.weight(.bold).monospacedDigit())
                                .foregroundStyle(Theme.textPrimary)
                            let why = stop.localizedWhy(chinese: chinese)
                            if !why.isEmpty {
                                Text(why)
                                    .font(.subheadline)
                                    .foregroundStyle(Theme.textSecondary)
                                    .multilineTextAlignment(.leading)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                        .padding(12)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(Theme.fill.opacity(0.6), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(XPress())
                .accessibilityElement(children: .combine)
                .accessibilityHint(chinese ? zh("在地圖上顯示這個站點") : "Shows this stop on the map")

                let tip = stop.localizedTip(chinese: chinese)
                if !tip.isEmpty {
                    Label(tip, systemImage: "lightbulb.fill")
                        .font(.footnote)
                        .foregroundStyle(Theme.textPrimary)
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(12)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(Theme.brandSubtle, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                        .accessibilityElement(children: .combine)
                }

                if index < plan.legs.count {
                    legRow(plan.legs[index])
                }
            }
            .padding(.bottom, last ? 0 : 6)
        }
    }

    @ViewBuilder
    private func legRow(_ leg: ItineraryLeg) -> some View {
        if let options = leg.options, !options.isEmpty {
            transitChoices(leg, options: options)
        } else {
            plainLegRow(leg)
        }
    }

    /// A hop over the walking limit: why, then each way to ride it, fastest first and outlined.
    private func transitChoices(_ leg: ItineraryLeg, options: [TransitOption]) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Label(
                chinese
                    ? zh("約 \(RouteText.distance(leg.distanceMeters, chinese: true))，太遠不宜步行")
                    : "\(RouteText.distance(leg.distanceMeters, chinese: false)), too far to walk",
                systemImage: "figure.walk.motion.trianglebadge.exclamationmark"
            )
            .font(.footnote.weight(.semibold))
            .foregroundStyle(Theme.textSecondary)
            ForEach(Array(options.enumerated()), id: \.element.id) { index, option in
                HStack(spacing: 12) {
                    Image(systemName: RouteText.modeSymbol(option.mode))
                        .font(.body.weight(.semibold))
                        .foregroundStyle(.white)
                        .frame(width: 40, height: 40)
                        .background(optionTint(option), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                    VStack(alignment: .leading, spacing: 2) {
                        Text(option.localizedTitle(chinese: chinese))
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(Theme.textPrimary)
                            .fixedSize(horizontal: false, vertical: true)
                        Text(option.localizedDetail(chinese: chinese))
                            .font(.footnote)
                            .foregroundStyle(Theme.textSecondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer(minLength: 8)
                    Text(RouteText.duration(option.minutes, chinese: chinese))
                        .font(.subheadline.weight(.semibold).monospacedDigit())
                        .foregroundStyle(Theme.textPrimary)
                }
                .padding(12)
                .background(Theme.surfaceElevated, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .stroke(index == 0 ? Theme.textPrimary : Theme.separator, lineWidth: index == 0 ? 2 : 1)
                )
                .accessibilityElement(children: .combine)
            }
        }
        .padding(.vertical, 10)
    }

    private func optionTint(_ option: TransitOption) -> Color {
        if let hex = option.lineColorHex, let value = UInt32(hex, radix: 16) { return Color(hex: value) }
        return option.mode == "bus" ? Color(hex: 0xE2231A) : Theme.ink
    }

    private func plainLegRow(_ leg: ItineraryLeg) -> some View {
        let mode = RouteText.modeName(leg.mode, chinese: chinese)
        let instruction = leg.localizedInstruction(chinese: chinese)
        let detail = instruction.isEmpty ? mode : instruction
        return HStack(alignment: .top, spacing: 6) {
            Image(systemName: RouteText.modeSymbol(leg.mode))
            Text(detail)
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
        }
        .font(.footnote.weight(.semibold))
        .foregroundStyle(Theme.brandText)
        .padding(.vertical, 10)
        .accessibilityElement(children: .combine)
    }

    /// Ask AI, then the main action, as liquid glass capsules like the tab bar and the AI composer.
    /// The main action is black glass while it can still be done, and clear glass once it is done.
    private var actionBar: some View {
        let pending = !isSaved || (isMine && upload == .none)
        return HStack(spacing: 10) {
            Button {
                UIImpactFeedbackGenerator(style: .light).impactOccurred()
                onAsk(plan)
            } label: {
                Label(chinese ? zh("問 AI") : "Ask AI", systemImage: "sparkles")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Theme.textPrimary)
                    .padding(.horizontal, 18)
                    .frame(height: Self.barHeight)
                    .modifier(GlassCapsule(tint: nil))
            }
            .buttonStyle(.plain)
            .accessibilityLabel(chinese ? zh("請 AI 修改這條路線") : "Ask AI to change this route")

            Button(action: primaryAction) {
                HStack(spacing: 8) {
                    if uploading {
                        ProgressView().tint(pending ? Theme.onBrand : Theme.textPrimary)
                    } else {
                        Image(systemName: primarySymbol)
                    }
                    Text(primaryTitle).lineLimit(1)
                }
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(pending ? Theme.onBrand : Theme.textPrimary)
                .frame(maxWidth: .infinity)
                .frame(height: Self.barHeight)
                .modifier(GlassCapsule(tint: pending ? Theme.brand : nil))
            }
            .buttonStyle(.plain)
            .disabled(uploading || (!isMine && isSaved))
        }
        .padding(.horizontal, 16)
        .padding(.bottom, XTabBar.bottomGap)
        .ignoresSafeArea(edges: .bottom)
    }

    private static let barHeight: CGFloat = 52

    private var primaryTitle: String {
        if !isSaved { return chinese ? zh("儲存路線") : "Save route" }
        if !isMine { return chinese ? zh("已儲存") : "Saved" }
        switch upload {
        case .none: return chinese ? zh("上傳到社群") : "Upload to community"
        case .review: return chinese ? zh("審核中") : "In review"
        case .live: return chinese ? zh("已分享到社群") : "Shared with the community"
        }
    }

    private var primarySymbol: String {
        if !isSaved { return "bookmark" }
        if !isMine { return "bookmark.fill" }
        switch upload {
        case .none: return "square.and.arrow.up.on.square"
        case .review: return "clock"
        case .live: return "checkmark.circle"
        }
    }

    private func primaryAction() {
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        if !isSaved {
            onSave(plan)
        } else if isMine {
            if upload == .none { uploadRequest = plan } else { confirmingRemoval = true }
        }
    }

    private func startUpload(_ plan: Itinerary, tags: [String]) {
        uploading = true
        Task {
            let outcome = await onUpload(plan, tags)
            uploading = false
            if case .failed = outcome {
                UINotificationFeedbackGenerator().notificationOccurred(.error)
            } else {
                UINotificationFeedbackGenerator().notificationOccurred(.success)
                draft = plan
            }
            let text = outcome.message(chinese: chinese)
            toast = text
            try? await Task.sleep(for: .seconds(3.5))
            if toast == text { toast = nil }
        }
    }

    private func focus(_ stop: ItineraryStop) {
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        focusedStop = stop.id
        withAnimation(reduceMotion ? nil : Motion.spring) { detent = .peek }
        mapState.show(MKCoordinateRegion(
            center: CLLocationCoordinate2D(latitude: stop.latitude, longitude: stop.longitude),
            span: MKCoordinateSpan(latitudeDelta: 0.008, longitudeDelta: 0.008)
        ), overRoute: true)
        cameraToken = mapState.focusToken
    }

    // MARK: Times

    /// Suggested clock times from the next quarter hour, so the stop boxes read like a day plan.
    private var schedule: [(Date, Date)] {
        var cursor = startTime
        var result: [(Date, Date)] = []
        for (index, stop) in plan.stops.enumerated() {
            let leave = cursor.addingTimeInterval(Double(max(stop.dwellMin, 10)) * 60)
            result.append((cursor, leave))
            let travel = index < plan.legs.count ? plan.legs[index].minutes : 0
            cursor = leave.addingTimeInterval(Double(travel) * 60)
        }
        return result
    }

    private static let clock: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateFormat = "HH:mm"
        return formatter
    }()

    private static func nextQuarterHour(after date: Date) -> Date {
        let calendar = Calendar.current
        let minute = calendar.component(.minute, from: date)
        let add = (15 - minute % 15) % 15
        let rounded = calendar.date(byAdding: .minute, value: add == 0 ? 15 : add, to: date) ?? date
        return calendar.date(bySetting: .second, value: 0, of: rounded) ?? rounded
    }

    private static func region(fitting coordinates: [CLLocationCoordinate2D]) -> MKCoordinateRegion {
        guard let first = coordinates.first else { return MapState.hongKong }
        if coordinates.count == 1 {
            return MKCoordinateRegion(center: first, span: MKCoordinateSpan(latitudeDelta: 0.03, longitudeDelta: 0.03))
        }
        var minLat = first.latitude
        var maxLat = first.latitude
        var minLon = first.longitude
        var maxLon = first.longitude
        for coordinate in coordinates.dropFirst() {
            minLat = min(minLat, coordinate.latitude)
            maxLat = max(maxLat, coordinate.latitude)
            minLon = min(minLon, coordinate.longitude)
            maxLon = max(maxLon, coordinate.longitude)
        }
        let center = CLLocationCoordinate2D(latitude: (minLat + maxLat) / 2, longitude: (minLon + maxLon) / 2)
        return MKCoordinateRegion(
            center: center,
            span: MKCoordinateSpan(
                latitudeDelta: max(0.02, (maxLat - minLat) * 1.6),
                longitudeDelta: max(0.02, (maxLon - minLon) * 1.6)
            )
        )
    }
}

/// A round liquid glass button floating on the map.
private struct GlassIconButton: View {
    var symbol: String
    var label: String
    var action: () -> Void

    var body: some View {
        Button {
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
            action()
        } label: {
            Image(systemName: symbol)
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(Theme.textPrimary)
                .frame(width: 44, height: 44)
                .modifier(GlassCircle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }
}

private struct GlassCircle: ViewModifier {
    func body(content: Content) -> some View {
        if #available(iOS 26, *) {
            content.glassEffect(.regular.interactive(), in: Circle())
        } else {
            content
                .background(.regularMaterial, in: Circle())
                .shadow(color: Theme.cardShadow, radius: 8, y: 2)
        }
    }
}

private struct GlassCapsule: ViewModifier {
    var tint: Color?

    func body(content: Content) -> some View {
        if #available(iOS 26, *) {
            content.glassEffect(tint.map { Glass.regular.tint($0).interactive() } ?? .regular.interactive(), in: Capsule())
        } else {
            content
                .background(tint.map { AnyShapeStyle($0) } ?? AnyShapeStyle(.regularMaterial), in: Capsule())
                .shadow(color: Theme.cardShadow, radius: 8, y: 2)
        }
    }
}

private struct TightLabel: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 4) {
            configuration.icon
            configuration.title
        }
    }
}
