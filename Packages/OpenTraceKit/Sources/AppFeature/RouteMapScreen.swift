import MapKit
import SwiftUI
import UIKit
import WTCore
import WTDesignSystem
import WTMap

struct RouteMapScreen: View {
    var weatherText: String
    var isSaved: Bool
    var isMine: Bool
    var upload: SavedRoute.Upload
    var onClose: () -> Void
    var onAsk: (Itinerary) -> Void
    var onSave: (Itinerary) -> Void
    var onUpload: (Itinerary) async -> ContentStore.UploadOutcome
    var onRemoveFromCommunity: (Itinerary) -> Void

    @Environment(\.locale) private var locale
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var mapState: MapState
    @State private var cameraToken = 0
    @State private var detent = PanelDetent.half
    @State private var tab = 1
    @State private var focusedStop: String?
    @State private var draft: Itinerary
    @State private var editing = false
    @State private var addingStop = false
    @State private var uploadRequest: Itinerary?
    @State private var uploading = false
    @State private var confirmingRemoval = false
    @State private var toast: String?
    private let catalog = PlaceCatalog.shared
    private let startTime: Date

    init(
        plan: Itinerary,
        weatherText: String = "",
        isSaved: Bool = true,
        isMine: Bool = true,
        upload: SavedRoute.Upload = .none,
        onClose: @escaping () -> Void,
        onAsk: @escaping (Itinerary) -> Void = { _ in },
        onSave: @escaping (Itinerary) -> Void = { _ in },
        onUpload: @escaping (Itinerary) async -> ContentStore.UploadOutcome = { _ in .review },
        onRemoveFromCommunity: @escaping (Itinerary) -> Void = { _ in }
    ) {
        _draft = State(initialValue: plan)
        self.weatherText = weatherText
        self.isSaved = isSaved
        self.isMine = isMine
        self.upload = upload
        self.onClose = onClose
        self.onAsk = onAsk
        self.onSave = onSave
        self.onUpload = onUpload
        self.onRemoveFromCommunity = onRemoveFromCommunity
        let coordinates = plan.stops.map { CLLocationCoordinate2D(latitude: $0.latitude, longitude: $0.longitude) }
        _mapState = State(initialValue: MapState(region: Self.region(fitting: coordinates)))
        startTime = Self.nextQuarterHour(after: Date())
    }

    var body: some View {
        ZStack(alignment: .bottom) {
            MapCanvas(
                state: $mapState,
                pins: pins,
                route: coordinates,
                focusToken: cameraToken,
                bottomInset: sheetHeight
            )
            .ignoresSafeArea()

            VStack {
                HStack {
                    circleButton(symbol: "chevron.left", label: chinese ? zh("返回") : "Back", action: onClose)
                    Spacer()
                    if !editing {
                        circleButton(symbol: "pencil", label: chinese ? zh("編輯路線") : "Edit route") {
                            startEditing()
                        }
                    }
                    ShareLink(item: RouteText.shareText(plan, chinese: chinese)) {
                        Image(systemName: "square.and.arrow.up")
                            .font(.body.weight(.semibold))
                            .foregroundStyle(Theme.textPrimary)
                            .frame(width: 44, height: 44)
                            .background(Theme.surfaceElevated.opacity(0.96), in: Circle())
                            .softShadow()
                    }
                    .accessibilityLabel(chinese ? zh("傳送路線") : "Send route")
                }
                .padding(.horizontal, 16)
                .padding(.top, 6)
                Spacer()
            }

            BottomPanel(detent: $detent) {
                ScrollView {
                    details
                        .padding(.bottom, 84)
                }
                .scrollIndicators(.hidden)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            }
            .frame(height: sheetHeight)

            if editing { editBar } else { actionBar }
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
        .uploadConfirmation($uploadRequest, chinese: chinese, onUpload: startUpload)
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
        .sheet(isPresented: $addingStop) {
            AddStopSheet(chinese: chinese, near: plan.stops.last, excluded: Set(plan.stops.map(\.id)), onPick: addStop)
                .presentationDetents([.medium, .large])
                .presentationCornerRadius(28)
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
                Text(plan.title)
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

            if editing {
                Text(chinese ? zh("調整站點次序、移除或加入新站點，完成後會儲存到「我的路線」。") : "Reorder, remove or add stops. Done saves it to My Routes.")
                    .font(.footnote)
                    .foregroundStyle(Theme.textSecondary)
                    .padding(12)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Theme.brandSubtle, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    .padding(.vertical, 8)
            }

            XTopTabs(items: chinese ? [zh("概覽"), zh("站點")] : ["Overview", "Stops"], selection: $tab)
                .padding(.horizontal, -16)

            if tab == 0 { overview.padding(.top, 16) } else { timeline.padding(.top, 16) }
        }
    }

    private var overview: some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 8) {
                Text(chinese ? zh("路線") : "Route")
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(Theme.textPrimary)
                Text(RouteText.routeLine(plan, chinese: chinese))
                    .font(.subheadline)
                    .foregroundStyle(Theme.textPrimary)
                    .fixedSize(horizontal: false, vertical: true)
                if !plan.summary.isEmpty, plan.summary != plan.title {
                    Text(plan.summary)
                        .font(.subheadline)
                        .foregroundStyle(Theme.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Text(RouteText.meta(plan, chinese: chinese))
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(Theme.brandText)
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Theme.fill.opacity(0.6), in: RoundedRectangle(cornerRadius: 16, style: .continuous))

            if !weatherText.isEmpty {
                HStack {
                    Text(todayLine).font(.subheadline.weight(.bold))
                    Spacer()
                    Label(weatherText, systemImage: "cloud.sun.fill")
                        .font(.subheadline.weight(.semibold).monospacedDigit())
                }
                .foregroundStyle(Theme.onInk)
                .padding(.horizontal, 16)
                .frame(height: 52)
                .background(Theme.ink, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                .accessibilityElement(children: .combine)
            }

            let notes = plan.safetyNotes.filter { !$0.isEmpty }
            if !notes.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    Text(chinese ? zh("出發前留意") : "Good to know")
                        .font(.subheadline.weight(.bold))
                        .foregroundStyle(Theme.textPrimary)
                    ForEach(notes, id: \.self) { note in
                        Label(note, systemImage: "exclamationmark.circle")
                            .font(.subheadline)
                            .foregroundStyle(Theme.textSecondary)
                    }
                }
                .padding(14)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Theme.warningFill.opacity(0.12), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            }

            HStack(alignment: .top, spacing: 10) {
                Image(systemName: "toilet")
                    .foregroundStyle(Theme.brand)
                Text(chinese ? zh("每個站點附近的廁所、空調及座位，可在「地圖」的快捷按鈕中找到。") : "Toilets, air-con and seats near each stop are one tap away on the Map tab.")
                    .font(.footnote)
                    .foregroundStyle(Theme.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Theme.brandSubtle, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        }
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
                            if !stop.why.isEmpty {
                                Text(stop.why)
                                    .font(.subheadline)
                                    .foregroundStyle(Theme.textSecondary)
                                    .multilineTextAlignment(.leading)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                            if !stop.tip.isEmpty {
                                Label(stop.tip, systemImage: "lightbulb")
                                    .font(.footnote)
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

                if editing {
                    editControls(index: index)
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
                        Text(option.title)
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(Theme.textPrimary)
                            .lineLimit(2)
                        Text(option.detail)
                            .font(.footnote)
                            .foregroundStyle(Theme.textSecondary)
                            .lineLimit(2)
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
        let parts = [
            leg.distanceMeters > 0 ? RouteText.distance(leg.distanceMeters, chinese: chinese) : nil,
            leg.minutes > 0 ? RouteText.duration(leg.minutes, chinese: chinese) : nil,
        ].compactMap { $0 }
        let mode = RouteText.modeName(leg.mode, chinese: chinese)
        let detail = leg.instruction.isEmpty ? mode : leg.instruction
        return HStack(spacing: 6) {
            Image(systemName: RouteText.modeSymbol(leg.mode))
            Text(([detail] + parts).joined(separator: " · "))
                .lineLimit(2)
        }
        .font(.footnote.weight(.semibold))
        .foregroundStyle(Theme.brandText)
        .padding(.vertical, 10)
        .accessibilityElement(children: .combine)
    }

    private var actionBar: some View {
        HStack(spacing: 10) {
            Button {
                UIImpactFeedbackGenerator(style: .light).impactOccurred()
                onAsk(plan)
            } label: {
                Image(systemName: "sparkles")
                    .font(.body.weight(.semibold))
                    .foregroundStyle(Theme.textPrimary)
                    .frame(width: Theme.buttonHeight, height: Theme.buttonHeight)
                    .background(Theme.surfaceElevated, in: RoundedRectangle(cornerRadius: Theme.cornerButton, style: .continuous))
                    .softShadow()
            }
            .buttonStyle(XPress())
            .accessibilityLabel(chinese ? zh("請 AI 修改這條路線") : "Ask AI to change this route")
            InkButton(primaryTitle, symbol: primarySymbol, isLoading: uploading, action: primaryAction)
                .softShadow()
        }
        .padding(.horizontal, 16)
        .padding(.bottom, 8)
    }

    private var primaryTitle: String {
        if !isSaved { return chinese ? zh("儲存路線") : "Save route" }
        if !isMine { return chinese ? zh("已儲存") : "Saved" }
        switch upload {
        case .none: return chinese ? zh("上傳到社群") : "Upload to community"
        case .review: return chinese ? zh("審核中") : "In review"
        case .live: return chinese ? zh("已在主頁上線") : "Live on Home"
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

    private func startUpload(_ plan: Itinerary) {
        uploading = true
        Task {
            let outcome = await onUpload(plan)
            uploading = false
            if case .failed = outcome {
                UINotificationFeedbackGenerator().notificationOccurred(.error)
            } else {
                UINotificationFeedbackGenerator().notificationOccurred(.success)
            }
            let text = outcome.message(chinese: chinese)
            toast = text
            try? await Task.sleep(for: .seconds(3.5))
            if toast == text { toast = nil }
        }
    }

    private var editBar: some View {
        HStack(spacing: 10) {
            Button {
                UIImpactFeedbackGenerator(style: .light).impactOccurred()
                addingStop = true
            } label: {
                Label(chinese ? zh("加入站點") : "Add stop", systemImage: "plus")
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(Theme.textPrimary)
                    .padding(.horizontal, 18)
                    .frame(height: 48)
                    .background(Theme.surfaceElevated, in: Capsule())
                    .overlay(Capsule().stroke(Theme.separator, lineWidth: 1))
                    .softShadow()
            }
            .buttonStyle(XPress())
            Spacer(minLength: 0)
            Button {
                UINotificationFeedbackGenerator().notificationOccurred(.success)
                onSave(draft)
                withAnimation(reduceMotion ? nil : Motion.spring) { editing = false }
            } label: {
                Label(chinese ? zh("完成") : "Done", systemImage: "checkmark")
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(Theme.onInk)
                    .padding(.horizontal, 22)
                    .frame(height: 48)
                    .background(Theme.ink, in: Capsule())
                    .softShadow()
            }
            .buttonStyle(XPress())
            .accessibilityHint(chinese ? zh("儲存到我的路線") : "Saves to My Routes")
        }
        .padding(.horizontal, 16)
        .padding(.bottom, 8)
    }

    private func editControls(index: Int) -> some View {
        HStack(spacing: 8) {
            editButton("arrow.up", label: chinese ? zh("上移") : "Move up", disabled: index == 0) {
                moveStop(from: index, to: index - 1)
            }
            editButton("arrow.down", label: chinese ? zh("下移") : "Move down", disabled: index == plan.stops.count - 1) {
                moveStop(from: index, to: index + 1)
            }
            Spacer(minLength: 0)
            Button {
                UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                removeStop(at: index)
            } label: {
                Label(chinese ? zh("移除") : "Remove", systemImage: "trash")
                    .font(.footnote.weight(.bold))
                    .foregroundStyle(Theme.danger)
                    .padding(.horizontal, 12)
                    .frame(height: 34)
                    .background(Theme.danger.opacity(0.1), in: Capsule())
            }
            .buttonStyle(XPress())
            .disabled(plan.stops.count <= 1)
            .opacity(plan.stops.count <= 1 ? 0.4 : 1)
        }
        .padding(.top, 2)
    }

    private func editButton(_ symbol: String, label: String, disabled: Bool, action: @escaping () -> Void) -> some View {
        Button {
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
            action()
        } label: {
            Image(systemName: symbol)
                .font(.footnote.weight(.bold))
                .foregroundStyle(Theme.textPrimary)
                .frame(width: 34, height: 34)
                .background(Theme.fill, in: Circle())
                .frame(width: 44, height: 44)
                .contentShape(Circle())
        }
        .buttonStyle(XPress())
        .disabled(disabled)
        .opacity(disabled ? 0.35 : 1)
        .accessibilityLabel(label)
    }

    private func startEditing() {
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        withAnimation(reduceMotion ? nil : Motion.spring) {
            editing = true
            tab = 1
            if detent == .peek { detent = .half }
        }
    }

    private func moveStop(from: Int, to: Int) {
        guard plan.stops.indices.contains(from), plan.stops.indices.contains(to) else { return }
        withAnimation(reduceMotion ? nil : Motion.spring) {
            draft.stops.swapAt(from, to)
            draft.legs = CommunityContent.legs(for: draft.stops)
        }
        refit()
    }

    private func removeStop(at index: Int) {
        guard plan.stops.count > 1, plan.stops.indices.contains(index) else { return }
        withAnimation(reduceMotion ? nil : Motion.spring) {
            if focusedStop == draft.stops[index].id { focusedStop = nil }
            draft.stops.remove(at: index)
            draft.legs = CommunityContent.legs(for: draft.stops)
        }
        refit()
    }

    private func addStop(_ place: CatalogPlace) {
        addingStop = false
        UINotificationFeedbackGenerator().notificationOccurred(.success)
        withAnimation(reduceMotion ? nil : Motion.spring) {
            draft.stops.append(ItineraryStop(
                id: place.id,
                nameEn: place.nameEn,
                nameZh: place.nameZh,
                latitude: place.latitude,
                longitude: place.longitude,
                dwellMin: 40,
                why: "",
                tip: ""
            ))
            draft.legs = CommunityContent.legs(for: draft.stops)
        }
        refit()
    }

    private func refit() {
        mapState.show(Self.region(fitting: coordinates))
        cameraToken = mapState.focusToken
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

    private func circleButton(symbol: String, label: String, action: @escaping () -> Void) -> some View {
        Button {
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
            action()
        } label: {
            Image(systemName: symbol)
                .font(.body.weight(.semibold))
                .foregroundStyle(Theme.textPrimary)
                .frame(width: 44, height: 44)
                .background(Theme.surfaceElevated.opacity(0.96), in: Circle())
                .softShadow()
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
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

    private var todayLine: String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: chinese ? ChineseScript.dateLocaleIdentifier : "en_GB")
        formatter.dateFormat = chinese ? zh("M月d日 EEEE · 今日") : "d MMM EEE · Today"
        return formatter.string(from: Date())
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

/// Catalog places to add to a route, closest to the route's last stop first.
private struct AddStopSheet: View {
    var chinese: Bool
    var near: ItineraryStop?
    var excluded: Set<String>
    var onPick: (CatalogPlace) -> Void

    @State private var query = ""

    private var places: [(CatalogPlace, Double)] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return PlaceCatalog.shared
            .filter { !excluded.contains($0.id) }
            .filter { trimmed.isEmpty || $0.nameEn.lowercased().contains(trimmed) || zh($0.nameZh).contains(trimmed) || $0.nameZh.contains(trimmed) }
            .map { place in
                let meters = near.map {
                    GeoMath.distanceMeters(fromLat: $0.latitude, fromLon: $0.longitude, toLat: place.latitude, toLon: place.longitude)
                } ?? 0
                return (place, meters)
            }
            .sorted { $0.1 < $1.1 }
            .prefix(40)
            .map { $0 }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(chinese ? zh("加入站點") : "Add a stop")
                .font(.title3.weight(.heavy))
                .foregroundStyle(Theme.textPrimary)
                .accessibilityAddTraits(.isHeader)
                .padding(.top, 20)
            XSearchBar(text: $query, placeholder: chinese ? zh("搜尋地方") : "Search a place")
            ScrollView {
                LazyVStack(spacing: 8) {
                    ForEach(places, id: \.0.id) { place, meters in
                        Button { onPick(place) } label: {
                            HStack(spacing: 12) {
                                Image(systemName: CatalogCategory.symbol(place.category))
                                    .font(.system(size: 16, weight: .semibold))
                                    .foregroundStyle(CatalogCategory.tint(place.category))
                                    .frame(width: 40, height: 40)
                                    .background(CatalogCategory.tint(place.category).opacity(0.12), in: Circle())
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(chinese ? zh(place.nameZh) : place.nameEn)
                                        .font(.subheadline.weight(.bold))
                                        .foregroundStyle(Theme.textPrimary)
                                        .lineLimit(1)
                                    Text(near == nil
                                         ? CatalogCategory.title(place.category, chinese: chinese)
                                         : "\(CatalogCategory.title(place.category, chinese: chinese)) · \(RouteText.distance(Int(meters), chinese: chinese))")
                                        .font(.caption)
                                        .foregroundStyle(Theme.textSecondary)
                                }
                                Spacer(minLength: 8)
                                Image(systemName: "plus.circle.fill")
                                    .font(.title3)
                                    .foregroundStyle(Theme.brand)
                            }
                            .padding(10)
                            .background(Theme.fill.opacity(0.6), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(XPress())
                    }
                }
                .padding(.bottom, 16)
            }
            .scrollIndicators(.hidden)
        }
        .padding(.horizontal, 16)
        .background(Theme.surfaceElevated)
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
