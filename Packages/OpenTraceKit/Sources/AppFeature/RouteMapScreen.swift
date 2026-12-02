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
    @State private var selectedTransitMode: String?
    @State private var focusedStop: String?
    @State private var draft: Itinerary
    /// The line along the streets. Empty until directions arrive, so a straight line never flashes up.
    @State private var roadPath: [CLLocationCoordinate2D] = []
    @State private var uploadRequest: Itinerary?
    @State private var uploading = false
    @State private var confirmingRemoval = false
    @State private var confirmingDelete = false
    @State private var askSheet = false
    @State private var editMessages: [RouteEditMessage] = []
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
        .sheet(isPresented: $askSheet) {
            RouteEditSheet(
                current: draft,
                chinese: locale.prefersChinese,
                messages: $editMessages,
                onUpdate: { updated in
                    applyEditedRoute(updated, dismissSheet: false)
                }
            )
            .presentationDetents([.medium, .large])
            .presentationDragIndicator(.visible)
            .presentationCornerRadius(32)
            .presentationBackground(Theme.surface)
        }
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
        let modes = plan.legs.flatMap { leg -> [String] in
            var items = [leg.mode]
            if let options = leg.options { items += options.map(\.mode) }
            return items
        }.reduce(into: [String]()) { result, mode in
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
                    VStack(alignment: .leading, spacing: 10) {
                        HStack(spacing: 8) {
                            ForEach(modes, id: \.self) { mode in
                                transitModePill(mode)
                            }
                        }
                        if let active = selectedTransitMode, modes.contains(active) {
                            transitModeDetails(for: active)
                                .transition(.opacity.combined(with: .move(edge: .top)))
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

    @ViewBuilder
    private func transitModePill(_ mode: String) -> some View {
        let expandable = mode == "mtr" || mode == "bus"
        let selected = selectedTransitMode == mode
        if expandable {
            Button {
                UIImpactFeedbackGenerator(style: .light).impactOccurred()
                withAnimation(reduceMotion ? nil : .smooth(duration: 0.24)) {
                    selectedTransitMode = selected ? nil : mode
                }
            } label: {
                HStack(spacing: 5) {
                    Image(systemName: RouteText.modeSymbol(mode))
                    Text(RouteText.modeName(mode, chinese: chinese))
                    Image(systemName: "chevron.down")
                        .font(.system(size: 10, weight: .bold))
                        .rotationEffect(.degrees(selected ? 180 : 0))
                }
                .font(.footnote.weight(.semibold))
                .foregroundStyle(selected ? Theme.onBrand : Theme.textPrimary)
                .padding(.horizontal, 12)
                .frame(height: 32)
                .background(selected ? Theme.brand : Theme.surface, in: Capsule())
                .contentShape(Capsule())
            }
            .buttonStyle(XPress())
            .accessibilityLabel(RouteText.modeName(mode, chinese: chinese))
            .accessibilityHint(chinese ? zh("點按查看交通詳情") : "Tap to view transit details")
            .accessibilityAddTraits(selected ? .isSelected : [])
        } else {
            Label(RouteText.modeName(mode, chinese: chinese), systemImage: RouteText.modeSymbol(mode))
                .font(.footnote.weight(.semibold))
                .foregroundStyle(Theme.textPrimary)
                .padding(.horizontal, 12)
                .frame(height: 32)
                .background(Theme.surface, in: Capsule())
        }
    }

    private func transitModeDetails(for mode: String) -> some View {
        let matches = Array(plan.legs.enumerated()).compactMap { index, leg -> (Int, ItineraryLeg, [TransitOption])? in
            let options = (leg.options ?? []).filter { $0.mode == mode }
            if !options.isEmpty || leg.mode == mode {
                return (index, leg, options)
            }
            return nil
        }
        return VStack(alignment: .leading, spacing: 8) {
            ForEach(matches, id: \.1.id) { index, leg, options in
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 6) {
                        Text(legEndpoints(index: index, leg: leg))
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(Theme.textSecondary)
                            .lineLimit(1)
                        Spacer(minLength: 4)
                        if leg.distanceMeters > 0 {
                            Text(RouteText.distance(leg.distanceMeters, chinese: chinese))
                                .font(.caption)
                                .foregroundStyle(Theme.textSecondary)
                                .monospacedDigit()
                        }
                    }
                    if !options.isEmpty {
                        ForEach(options) { option in
                            transitOptionRow(option)
                        }
                    } else {
                        let instruction = leg.localizedInstruction(chinese: chinese)
                        let fallback = instruction.isEmpty ? RouteText.modeName(mode, chinese: chinese) : instruction
                        HStack(spacing: 12) {
                            Image(systemName: RouteText.modeSymbol(mode))
                                .font(.body.weight(.semibold))
                                .foregroundStyle(.white)
                                .frame(width: 36, height: 36)
                                .background(legTint(leg, mode: mode), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                            Text(fallback)
                                .font(.subheadline.weight(.medium))
                                .foregroundStyle(Theme.textPrimary)
                                .fixedSize(horizontal: false, vertical: true)
                            Spacer(minLength: 8)
                            if leg.minutes > 0 {
                                Text(RouteText.duration(leg.minutes, chinese: chinese))
                                    .font(.footnote.weight(.semibold).monospacedDigit())
                                    .foregroundStyle(Theme.textSecondary)
                            }
                        }
                        .padding(10)
                        .background(Theme.surface, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    }
                }
            }
        }
    }

    private func transitOptionRow(_ option: TransitOption) -> some View {
        HStack(spacing: 12) {
            Image(systemName: RouteText.modeSymbol(option.mode))
                .font(.body.weight(.semibold))
                .foregroundStyle(.white)
                .frame(width: 36, height: 36)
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
                .font(.footnote.weight(.semibold).monospacedDigit())
                .foregroundStyle(Theme.textPrimary)
        }
        .padding(10)
        .background(Theme.surface, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .accessibilityElement(children: .combine)
    }

    private func legEndpoints(index: Int, leg: ItineraryLeg) -> String {
        if index + 1 < plan.stops.count {
            let from = RouteText.stopName(plan.stops[index], chinese: chinese)
            let to = RouteText.stopName(plan.stops[index + 1], chinese: chinese)
            return "\(from) → \(to)"
        }
        return [leg.fromName, leg.toName].filter { !$0.isEmpty }.joined(separator: " → ")
    }

    private func legTint(_ leg: ItineraryLeg, mode: String) -> Color {
        if let hex = leg.lineColorHex, let value = UInt32(hex, radix: 16) { return Color(hex: value) }
        return mode == "bus" ? Color(hex: 0xE2231A) : Theme.brand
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
                askSheet = true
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
            showToast(text)
        }
    }

    private func applyEditedRoute(_ updated: Itinerary, dismissSheet: Bool) {
        var revised = updated
        revised.id = draft.id
        revised.createdAt = draft.createdAt
        draft = revised
        focusedStop = nil
        if dismissSheet { askSheet = false }
        if isSaved {
            onSave(revised)
        }
        let nextCoordinates = revised.stops.map { CLLocationCoordinate2D(latitude: $0.latitude, longitude: $0.longitude) }
        mapState.show(Self.region(fitting: nextCoordinates))
        cameraToken = mapState.focusToken
        UINotificationFeedbackGenerator().notificationOccurred(.success)
        if dismissSheet {
            showToast(locale.prefersChinese ? zh("路線已更新") : "Route updated")
        }
    }

    private func showToast(_ text: String) {
        toast = text
        Task {
            try? await Task.sleep(for: .seconds(3))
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

private struct RouteEditMessage: Identifiable, Equatable {
    enum Role: Equatable { case user, assistant }
    var id = UUID()
    var role: Role
    var text: String
    var plan: Itinerary?
    var previousPlan: Itinerary?
    var suggestions: [String] = []
    var undone = false
}

/// Bottom sheet for chatting with AI to modify the currently open route in place.
/// Follows the exact AI tab design: monochrome mark when empty, glass suggestion cards, glass composer.
private struct RouteEditSheet: View {
    var current: Itinerary
    var chinese: Bool
    @Binding var messages: [RouteEditMessage]
    var onUpdate: (Itinerary) -> Void

    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var input = ""
    @State private var busy = false
    @State private var activeTask: Task<Void, Never>?
    @FocusState private var focused: Bool

    private var canSend: Bool {
        !input.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !busy
    }

    private struct QuickPrompt: Identifiable {
        var id: String { title }
        var symbol: String
        var title: String
        var message: String
    }

    private var quickPrompts: [QuickPrompt] {
        if chinese {
            return [
                QuickPrompt(symbol: "fork.knife", title: zh("加美食站"), message: zh("加一個美食站")),
                QuickPrompt(symbol: "figure.walk", title: zh("輕鬆短程"), message: zh("把路線縮短輕鬆一點")),
                QuickPrompt(symbol: "umbrella", title: zh("室內避雨"), message: zh("改為室內或有蓋行程")),
                QuickPrompt(symbol: "sunset", title: zh("日落景點"), message: zh("加入適合看日落的站點")),
            ]
        }
        return [
            QuickPrompt(symbol: "fork.knife", title: "Add food", message: "Add a food stop to this route"),
            QuickPrompt(symbol: "figure.walk", title: "Shorter walk", message: "Make this route shorter and easier"),
            QuickPrompt(symbol: "umbrella", title: "Indoor", message: "Switch stops to indoor / rainy-day options"),
            QuickPrompt(symbol: "sunset", title: "Sunset spot", message: "Add a great sunset spot"),
        ]
    }

    var body: some View {
        VStack(spacing: 0) {
            header
            Hairline()
            if messages.isEmpty && !busy {
                emptyHero
            } else {
                transcript
            }
            if messages.isEmpty && !busy {
                promptButtons
            }
            composer
        }
        .background(Theme.surface)
        .onDisappear { activeTask?.cancel() }
    }

    private var header: some View {
        HStack {
            Text(chinese ? zh("與 AI 修改路線") : "Edit route with AI")
                .font(.title3.weight(.bold))
                .foregroundStyle(Theme.textPrimary)
                .accessibilityAddTraits(.isHeader)
            Spacer(minLength: 8)
            XIconButton("xmark", label: chinese ? zh("關閉") : "Close", size: 17) {
                dismiss()
            }
            .padding(.trailing, -10)
        }
        .padding(.horizontal, 20)
        .padding(.top, 16)
        .padding(.bottom, 8)
    }

    private var emptyHero: some View {
        AppLogoMark(size: 64, monochrome: true, tint: Theme.textSecondary.opacity(0.4))
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
            .contentShape(Rectangle())
            .onTapGesture { focused = false }
    }

    private var promptButtons: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            promptRow
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
        }
        .scrollBounceBehavior(.basedOnSize)
    }

    @ViewBuilder
    private var promptRow: some View {
        let pills = HStack(spacing: 10) {
            ForEach(quickPrompts) { prompt in
                SuggestionCard(symbol: prompt.symbol, title: prompt.title) {
                    send(prompt.message)
                }
            }
        }
        if #available(iOS 26, *) {
            GlassEffectContainer(spacing: 10) { pills }
        } else {
            pills
        }
    }

    private var transcript: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 16) {
                    ForEach(messages) { message in
                        bubble(message)
                            .id(message.id)
                    }
                    if !busy, let last = messages.last, last.role == .assistant, !last.suggestions.isEmpty {
                        suggestedReplies(last.suggestions)
                            .transition(.opacity)
                    }
                    if busy {
                        HStack(spacing: 6) {
                            Image(systemName: "ellipsis")
                                .symbolEffect(.variableColor.iterative, isActive: !reduceMotion)
                            Text(chinese ? zh("思考中…") : "Thinking…")
                        }
                        .font(.subheadline)
                        .foregroundStyle(Theme.textSecondary)
                        .id("thinking")
                    }
                    Color.clear.frame(height: 1).id("bottom")
                }
                .padding(.horizontal, 20)
                .padding(.top, 14)
                .padding(.bottom, 12)
            }
            .scrollDismissesKeyboard(.interactively)
            .scrollIndicators(.hidden)
            .onChange(of: messages.count) { _, _ in
                withAnimation(reduceMotion ? nil : .easeOut(duration: 0.2)) {
                    proxy.scrollTo("bottom", anchor: .bottom)
                }
            }
            .onChange(of: busy) { _, thinking in
                if thinking {
                    withAnimation(reduceMotion ? nil : .easeOut(duration: 0.2)) {
                        proxy.scrollTo("bottom", anchor: .bottom)
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func bubble(_ message: RouteEditMessage) -> some View {
        if message.role == .user {
            HStack {
                Spacer(minLength: 48)
                Text(message.text)
                    .font(.body)
                    .foregroundStyle(Theme.textPrimary)
                    .lineSpacing(3)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 10)
                    .background(Theme.fill, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
            }
        } else {
            VStack(alignment: .leading, spacing: 10) {
                Text(message.text)
                    .font(.body)
                    .foregroundStyle(Theme.textPrimary)
                    .lineSpacing(3)
                    .fixedSize(horizontal: false, vertical: true)
                if let updated = message.plan {
                    proposalCard(
                        updated,
                        previous: message.previousPlan,
                        undone: message.undone,
                        messageID: message.id
                    )
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func suggestedReplies(_ suggestions: [String]) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(suggestions, id: \.self) { suggestion in
                Button {
                    send(suggestion)
                } label: {
                    HStack(spacing: 8) {
                        Text(suggestion)
                            .font(.subheadline.weight(.medium))
                            .multilineTextAlignment(.leading)
                        Image(systemName: "arrow.up.right")
                            .font(.caption.weight(.bold))
                            .foregroundStyle(Theme.textSecondary)
                    }
                    .foregroundStyle(Theme.textPrimary)
                    .padding(.horizontal, 14)
                    .frame(minHeight: 38)
                    .modifier(GlassCapsule(tint: nil))
                }
                .buttonStyle(.plain)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func proposalCard(_ plan: Itinerary, previous: Itinerary?, undone: Bool, messageID: UUID) -> some View {
        let added = Set(plan.stops.map(\.id)).subtracting(previous?.stops.map(\.id) ?? [])
        return VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Image(systemName: undone ? "arrow.uturn.backward.circle" : "checkmark.circle.fill")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(undone ? Theme.textSecondary : Theme.brand)
                Text(undone
                    ? (chinese ? zh("已還原修改") : "Changes undone")
                    : (chinese ? zh("路線已更新") : "Route updated"))
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(undone ? Theme.textSecondary : Theme.brandText)
                Spacer(minLength: 4)
                if !added.isEmpty, !undone {
                    Text(chinese ? zh("+\(added.count) 個站") : "+\(added.count) added")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(Theme.brandText)
                        .padding(.horizontal, 8)
                        .frame(height: 22)
                        .background(Theme.brandSubtle, in: Capsule())
                }
            }
            Text(plan.localizedTitle(chinese: chinese))
                .font(.body.weight(.bold))
                .foregroundStyle(Theme.textPrimary)
                .fixedSize(horizontal: false, vertical: true)
            Text("\(RouteText.stopsCount(plan, chinese: chinese)) · \(RouteText.meta(plan, chinese: chinese))")
                .font(.footnote)
                .foregroundStyle(Theme.textSecondary)
            Text(RouteText.routeLine(plan, chinese: chinese))
                .font(.subheadline)
                .foregroundStyle(Theme.textPrimary)
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 8) {
                if let previous {
                    OutlineButton(
                        undone ? (chinese ? zh("重新套用") : "Reapply") : (chinese ? zh("還原") : "Undo"),
                        symbol: undone ? "arrow.uturn.forward" : "arrow.uturn.backward"
                    ) {
                        if let index = messages.firstIndex(where: { $0.id == messageID }) {
                            messages[index].undone.toggle()
                            onUpdate(messages[index].undone ? previous : plan)
                        }
                    }
                }
                if !undone {
                    InkButton(chinese ? zh("查看路線") : "View route", size: .compact) {
                        dismiss()
                    }
                }
            }
            .padding(.top, 4)
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.surface, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(Theme.separator, lineWidth: 1)
        )
    }

    private var composer: some View {
        HStack(alignment: .bottom, spacing: 8) {
            TextField(
                chinese ? zh("問我任何問題") : "Ask Anything",
                text: $input,
                axis: .vertical
            )
            .font(.body)
            .lineLimit(1...4)
            .focused($focused)
            .padding(.leading, 16)
            .padding(.vertical, 12)
            if busy {
                Button {
                    activeTask?.cancel()
                    busy = false
                } label: {
                    Image(systemName: "stop.fill")
                        .font(.system(size: 13, weight: .bold))
                        .foregroundStyle(Theme.onBrand)
                        .frame(width: 36, height: 36)
                        .background(Theme.brand, in: Circle())
                }
                .buttonStyle(.plain)
                .padding(.trailing, 6)
                .padding(.bottom, 6)
                .accessibilityLabel(chinese ? zh("停止回覆") : "Stop reply")
            } else {
                Button {
                    send(input)
                } label: {
                    Image(systemName: "arrow.up")
                        .font(.body.weight(.bold))
                        .foregroundStyle(Theme.onBrand)
                        .frame(width: 36, height: 36)
                        .background(Theme.brand, in: Circle())
                }
                .buttonStyle(.plain)
                .disabled(!canSend)
                .opacity(canSend ? 1 : 0.4)
                .padding(.trailing, 6)
                .padding(.bottom, 6)
                .accessibilityLabel(chinese ? zh("送出") : "Send")
            }
        }
        .modifier(SheetComposerGlass())
        .padding(.horizontal, 16)
        .padding(.top, 4)
        .padding(.bottom, 10)
    }

    private func send(_ raw: String) {
        let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, !busy else { return }
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        input = ""
        focused = false
        messages.append(RouteEditMessage(role: .user, text: text))
        let history = messages.map { ($0.role == .user ? "user" : "assistant", $0.text) }
        let basePlan = current
        busy = true
        activeTask?.cancel()
        activeTask = Task {
            let configuration = AppConfiguration.load()
            let catalog = PlaceCatalog.load()
            let planner = DeepSeekPlanner(apiKey: configuration.deepSeekAPIKey, model: configuration.deepSeekModel)
            let reply = await planner.editRoute(
                current: basePlan,
                history: history,
                catalog: catalog,
                chinese: chinese
            )
            guard !Task.isCancelled else { return }
            var finalPlan = reply.plan
            if let proposed = finalPlan {
                let ruled = await TravelRule.apply(to: proposed, from: nil, chinese: chinese)
                guard !Task.isCancelled else { return }
                finalPlan = ruled.plan
            }
            busy = false
            guard !reply.text.isEmpty || finalPlan != nil else { return }
            if let finalPlan {
                onUpdate(finalPlan)
            }
            messages.append(RouteEditMessage(
                role: .assistant,
                text: reply.text,
                plan: finalPlan,
                previousPlan: finalPlan == nil ? nil : basePlan,
                suggestions: reply.suggestions
            ))
        }
    }
}

private struct SheetComposerGlass: ViewModifier {
    private static let shape = RoundedRectangle(cornerRadius: 26, style: .continuous)
    private static let tint = Color(uiColor: UIColor { traits in
        traits.userInterfaceStyle == .dark
            ? UIColor(white: 0, alpha: 0.2)
            : UIColor(white: 1, alpha: 0.6)
    })

    func body(content: Content) -> some View {
        if #available(iOS 26, *) {
            content.glassEffect(.regular.tint(Self.tint), in: Self.shape)
        } else {
            content
                .background(Theme.fill, in: Self.shape)
        }
    }
}
