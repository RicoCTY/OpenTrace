import MapKit
import SwiftUI
import UIKit
import WTCore
import WTDesignSystem
import WTMap

struct RouteMapScreen: View {
    var plan: Itinerary
    var onClose: () -> Void

    @Environment(\.locale) private var locale
    @State private var mapState: MapState
    @State private var cameraToken = 0
    @State private var detent = PanelDetent.half

    init(plan: Itinerary, onClose: @escaping () -> Void) {
        self.plan = plan
        self.onClose = onClose
        let coordinates = plan.stops.map { CLLocationCoordinate2D(latitude: $0.latitude, longitude: $0.longitude) }
        _mapState = State(initialValue: MapState(region: Self.region(fitting: coordinates)))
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
                    circleButton(
                        symbol: "chevron.left",
                        label: asksInChinese ? "返回" : "Back",
                        action: onClose
                    )
                    Spacer()
                }
                .padding(.leading, 16)
                .padding(.top, 6)
                Spacer()
            }

            BottomPanel(detent: $detent) {
                ScrollView {
                    routeDetails
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            }
            .frame(height: sheetHeight)
        }
        .background(Theme.background)
        .onAppear {
            mapState.panelHeight = sheetHeight
            mapState.show(Self.region(fitting: coordinates))
            cameraToken = mapState.focusToken
        }
        .onChange(of: sheetHeight) { _, new in
            mapState.panelHeight = new
        }
    }

    private var sheetHeight: CGFloat {
        switch detent {
        case .peek: 300
        case .half: 520
        case .full: 640
        }
    }

    private var asksInChinese: Bool {
        locale.language.languageCode == .chinese
    }

    private var chinese: Bool {
        HomeScreen.usesChinese(plan, localeChinese: asksInChinese)
    }

    private var safetyText: String {
        plan.safetyNotes.filter { !$0.isEmpty }.joined(separator: "\n")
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
                title: stopName(stop),
                symbol: "\(index + 1).circle.fill",
                selected: index == 0
            )
        }
    }

    private var routeDetails: some View {
        VStack(alignment: .leading, spacing: 14) {
                VStack(alignment: .leading, spacing: 6) {
                    Text(plan.title)
                        .font(.title3.bold())
                        .foregroundStyle(Theme.textPrimary)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityAddTraits(.isHeader)
                    Text(HomeScreen.meta(plan, chinese: chinese))
                        .font(.subheadline)
                        .foregroundStyle(Theme.textSecondary)
                    if !plan.summary.isEmpty, plan.summary != plan.title {
                        Text(plan.summary)
                            .font(.subheadline)
                            .foregroundStyle(Theme.textSecondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }

                VStack(alignment: .leading, spacing: 16) {
                    ForEach(Array(plan.stops.enumerated()), id: \.element.id) { index, stop in
                        VStack(alignment: .leading, spacing: 8) {
                            stopRow(index: index, stop: stop)
                            if index < plan.legs.count {
                                legLine(plan.legs[index])
                            }
                        }
                    }
                }

                if !safetyText.isEmpty {
                    Text(safetyText)
                        .font(.caption)
                        .foregroundStyle(Theme.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .padding(.bottom, 8)
            .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func stopRow(index: Int, stop: ItineraryStop) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Text("\(index + 1)")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(Theme.brand)
                .frame(width: 28, height: 28)
                .background(Theme.brandSubtle, in: Circle())
            VStack(alignment: .leading, spacing: 4) {
                Text(stopName(stop))
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Theme.textPrimary)
                    .fixedSize(horizontal: false, vertical: true)
                if !stop.why.isEmpty {
                    Text(stop.why)
                        .font(.subheadline)
                        .foregroundStyle(Theme.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if !stop.tip.isEmpty {
                    Text(stop.tip)
                        .font(.caption)
                        .foregroundStyle(Theme.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .accessibilityElement(children: .combine)
    }

    private func legLine(_ leg: ItineraryLeg) -> some View {
        let mode = modeName(leg.mode)
        let detail = leg.instruction.isEmpty ? mode : "\(mode) · \(leg.instruction)"
        return HStack(alignment: .firstTextBaseline, spacing: 12) {
            Image(systemName: modeSymbol(leg.mode))
                .font(.caption.weight(.semibold))
                .frame(width: 28)
                .accessibilityHidden(true)
            Text(detail)
                .font(.caption.weight(.semibold))
                .frame(maxWidth: .infinity, alignment: .leading)
                .fixedSize(horizontal: false, vertical: true)
        }
        .foregroundStyle(Theme.brandText)
    }

    private func stopName(_ stop: ItineraryStop) -> String {
        let preferred = chinese ? stop.nameZh : stop.nameEn
        if !preferred.isEmpty { return preferred }
        let fallback = chinese ? stop.nameEn : stop.nameZh
        return fallback.isEmpty ? stop.id : fallback
    }

    private func modeName(_ mode: String) -> String {
        switch mode {
        case "mtr": chinese ? "港鐵" : "MTR"
        case "bus": chinese ? "巴士" : "Bus"
        default: chinese ? "步行" : "Walk"
        }
    }

    private func modeSymbol(_ mode: String) -> String {
        switch mode {
        case "mtr": "train.side.front.car"
        case "bus": "bus"
        default: "figure.walk"
        }
    }

    private func circleButton(symbol: String, label: String, action: @escaping () -> Void) -> some View {
        Button {
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
            action()
        } label: {
            Image(systemName: symbol)
                .font(.body.weight(.semibold))
                .foregroundStyle(Theme.textPrimary)
                .frame(width: 40, height: 40)
                .background(Theme.surface.opacity(0.96), in: Circle())
                .softShadow()
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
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
