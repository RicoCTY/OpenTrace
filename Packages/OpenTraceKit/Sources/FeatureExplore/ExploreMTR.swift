import CoreLocation
import MapKit
import SwiftUI
import WTDesignSystem
import WTMap
import WTTransit
import WTCore

struct MTRPlanner: View {
    var chinese: Bool
    var selectedPin: WTMap.MapPin?
    @State private var fromQuery = ""
    @State private var fromName = ""
    @State private var toQuery = ""
    @State private var toName = ""
    @State private var fromCoord: CLLocationCoordinate2D?
    @State private var toCoord: CLLocationCoordinate2D?
    @State private var journey: MTRJourney?
    @State private var notice = ""
    @State private var busy = false
    @State private var locator = MTRLocator()
    @FocusState private var toFocused: Bool
    @FocusState private var fromFocused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 8) {
                Image(systemName: "tram.fill")
                    .font(.system(size: 13, weight: .bold))
                    .foregroundStyle(.white)
                    .frame(width: 26, height: 26)
                    .background(Self.mtrRed, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                Text(chinese ? zh("港鐵路線") : "MTR journey")
                    .font(.headline)
                    .foregroundStyle(Theme.textPrimary)
                    .accessibilityAddTraits(.isHeader)
                Spacer()
            }

            HStack(alignment: .center, spacing: 10) {
                VStack(alignment: .leading, spacing: 0) {
                    fromRow
                    Rectangle().fill(Theme.separator).frame(height: 1).padding(.leading, 30)
                    toRow
                }
                .overlay(alignment: .leading) {
                    VStack(spacing: 3) {
                        ForEach(0..<3, id: \.self) { _ in
                            Circle().fill(Theme.stroke).frame(width: 3, height: 3)
                        }
                    }
                    .padding(.leading, 6.5)
                    .accessibilityHidden(true)
                }
                Button(action: swap) {
                    Image(systemName: "arrow.up.arrow.down")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Theme.textPrimary)
                        .frame(width: 40, height: 40)
                        .background(Theme.surfaceElevated, in: Circle())
                        .overlay(Circle().stroke(Theme.separator, lineWidth: 1))
                }
                .buttonStyle(.plain)
                .accessibilityLabel(chinese ? zh("對調起點和終點") : "Swap start and destination")
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 6)
            .background(Theme.fill.opacity(0.55), in: RoundedRectangle(cornerRadius: 18, style: .continuous))

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    suggestion(chinese ? zh("我的位置") : "My location", symbol: "location.fill") {
                        Task { await useMyLocation() }
                    }
                    if let selectedPin {
                        if fromCoord == nil {
                            suggestion(chinese ? zh("由\(selectedPin.title)出發") : "From \(selectedPin.title)", symbol: "mappin.circle") {
                                use(pin: selectedPin, asOrigin: true)
                            }
                        }
                        if toCoord == nil {
                            suggestion(chinese ? zh("前往\(selectedPin.title)") : "To \(selectedPin.title)", symbol: "flag") {
                                use(pin: selectedPin, asOrigin: false)
                            }
                        }
                    }
                }
            }
            .scrollBounceBehavior(.basedOnSize)

            if busy {
                VStack(alignment: .leading, spacing: 10) {
                    SkeletonLine(width: 140, height: 22)
                    Skeleton(cornerRadius: 4).frame(height: 8)
                    SkeletonLine(width: 220, height: 12)
                    SkeletonLine(width: 180, height: 12)
                }
                .padding(16)
                .background(Theme.surfaceElevated, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).stroke(Theme.separator, lineWidth: 1))
            } else if let journey {
                journeyCard(journey)
            } else if !notice.isEmpty {
                Label(notice, systemImage: "exclamationmark.circle")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Theme.danger)
            }
        }
        .onChange(of: fromQuery) { _, new in
            if new != fromName {
                fromCoord = nil
                journey = nil
            }
        }
        .onChange(of: toQuery) { _, new in
            if new != toName {
                toCoord = nil
                journey = nil
            }
        }
    }

    private static let mtrRed = Color(hex: 0xE2231A)

    private func suggestion(_ title: String, symbol: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(title, systemImage: symbol)
                .font(.footnote.weight(.semibold))
                .foregroundStyle(Theme.textPrimary)
                .lineLimit(1)
                .padding(.horizontal, 12)
                .frame(height: 34)
                .background(Theme.surfaceElevated, in: Capsule())
                .overlay(Capsule().stroke(Theme.separator, lineWidth: 1))
        }
        .buttonStyle(.plain)
    }

    private var fromRow: some View {
        HStack(spacing: 14) {
            Circle()
                .stroke(Theme.textPrimary, lineWidth: 2.5)
                .frame(width: 12, height: 12)
                .padding(.leading, 2)
            TextField(chinese ? zh("由哪裡出發？") : "Where from?", text: $fromQuery)
                .font(.body)
                .foregroundStyle(Theme.textPrimary)
                .focused($fromFocused)
                .submitLabel(.search)
                .onSubmit { Task { await search(fromQuery, asOrigin: true) } }
        }
        .frame(height: 46)
    }

    private var toRow: some View {
        HStack(spacing: 14) {
            Image(systemName: "mappin")
                .font(.system(size: 15, weight: .bold))
                .foregroundStyle(Self.mtrRed)
                .frame(width: 16)
            TextField(chinese ? zh("去哪裡？") : "Where to?", text: $toQuery)
                .font(.body)
                .foregroundStyle(Theme.textPrimary)
                .focused($toFocused)
                .submitLabel(.search)
                .onSubmit { Task { await search(toQuery, asOrigin: false) } }
        }
        .frame(height: 46)
    }

    private func journeyCard(_ journey: MTRJourney) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .firstTextBaseline) {
                Text(chinese ? zh("\(journey.minutes) 分鐘") : "\(journey.minutes) min")
                    .font(.title2.weight(.heavy))
                    .foregroundStyle(Theme.textPrimary)
                    .monospacedDigit()
                Spacer()
                Text(arrival(journey))
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Theme.textSecondary)
                    .monospacedDigit()
            }
            segmentBar(journey)
            Text(transferText(journey.interchanges))
                .font(.footnote.weight(.semibold))
                .foregroundStyle(Theme.textSecondary)
            VStack(alignment: .leading, spacing: 0) {
                if journey.accessMinutes > 0 {
                    walkStep(chinese ? zh("步行 \(journey.accessMinutes) 分鐘到\(name(journey.origin))站") : "Walk \(journey.accessMinutes) min to \(name(journey.origin))")
                }
                if journey.rides.isEmpty {
                    walkStep(chinese ? zh("兩地最近的車站都是\(name(journey.origin))站，步行即可。") : "Both places are nearest \(name(journey.origin)). Just walk.")
                }
                ForEach(journey.rides) { ride in
                    rideStep(ride)
                }
                if journey.egressMinutes > 0 {
                    walkStep(chinese ? zh("步行 \(journey.egressMinutes) 分鐘到目的地") : "Walk \(journey.egressMinutes) min to your destination")
                }
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.surfaceElevated, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).stroke(Theme.separator, lineWidth: 1))
    }

    /// Each leg's share of the trip, walks in grey and rides in their line colour.
    private func segmentBar(_ journey: MTRJourney) -> some View {
        let parts: [(Color, Int)] = [(Theme.stroke, journey.accessMinutes)]
            + journey.rides.map { (lineColor($0.line), max(1, $0.minutes)) }
            + [(Theme.stroke, journey.egressMinutes)]
        let total = max(1, parts.reduce(0) { $0 + $1.1 })
        return GeometryReader { geo in
            HStack(spacing: 2) {
                ForEach(Array(parts.enumerated()), id: \.offset) { _, part in
                    if part.1 > 0 {
                        Capsule()
                            .fill(part.0)
                            .frame(width: max(6, (geo.size.width - CGFloat(parts.count) * 2) * CGFloat(part.1) / CGFloat(total)))
                    }
                }
            }
        }
        .frame(height: 8)
        .accessibilityHidden(true)
    }

    private func rideStep(_ ride: MTRRide) -> some View {
        let color = lineColor(ride.line)
        return HStack(alignment: .top, spacing: 12) {
            VStack(spacing: 0) {
                Circle().stroke(color, lineWidth: 3).frame(width: 12, height: 12).background(Circle().fill(Theme.surfaceElevated))
                Rectangle().fill(color).frame(width: 4).frame(maxHeight: .infinity)
                Circle().stroke(color, lineWidth: 3).frame(width: 12, height: 12).background(Circle().fill(Theme.surfaceElevated))
            }
            .frame(width: 16)
            VStack(alignment: .leading, spacing: 6) {
                Text(name(ride.from))
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(Theme.textPrimary)
                HStack(spacing: 6) {
                    Text(ride.line.rawValue)
                        .font(.caption2.weight(.heavy))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 6)
                        .frame(height: 20)
                        .background(color, in: RoundedRectangle(cornerRadius: 5, style: .continuous))
                    Text(chinese ? zh(ride.line.nameZh) : "\(ride.line.nameEn) line")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(Theme.textPrimary)
                }
                Text(chinese ? zh("\(ride.stops) 個站，約 \(ride.minutes) 分鐘") : "\(ride.stops) stops, about \(ride.minutes) min")
                    .font(.footnote)
                    .foregroundStyle(Theme.textSecondary)
                    .monospacedDigit()
                Text(name(ride.to))
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(Theme.textPrimary)
                    .padding(.top, 2)
            }
            .padding(.vertical, 2)
        }
        .fixedSize(horizontal: false, vertical: true)
        .padding(.vertical, 4)
        .accessibilityElement(children: .combine)
    }

    private func walkStep(_ text: String) -> some View {
        HStack(alignment: .center, spacing: 12) {
            Image(systemName: "figure.walk")
                .font(.system(size: 11, weight: .bold))
                .foregroundStyle(Theme.textSecondary)
                .frame(width: 16, height: 22)
            Text(text)
                .font(.footnote)
                .foregroundStyle(Theme.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.vertical, 6)
    }

    private func lineColor(_ line: MTRLine) -> Color {
        Color(hex: UInt32(line.colorHex, radix: 16) ?? 0x2F6FED)
    }

    private func arrival(_ journey: MTRJourney) -> String {
        let formatter = DateFormatter()
        formatter.dateFormat = "HH:mm"
        let time = formatter.string(from: Date().addingTimeInterval(Double(journey.minutes) * 60))
        return chinese ? zh("約 \(time) 到達") : "Arrive around \(time)"
    }

    private func transferText(_ count: Int) -> String {
        if count == 0 { return chinese ? zh("無需轉車") : "No transfer" }
        return chinese ? zh("轉乘 \(count) 次") : "\(count) transfer\(count == 1 ? "" : "s")"
    }

    private func name(_ station: MTRStation) -> String {
        chinese ? zh(station.nameZh) : station.nameEn
    }

    private func useMyLocation() async {
        busy = true
        defer { busy = false }
        guard let location = await locator.locate() else {
            notice = chinese ? zh("未能取得你的位置") : "Couldn't find your location"
            return
        }
        fromCoord = location.coordinate
        fromName = chinese ? zh("我的位置") : "My location"
        fromQuery = fromName
        notice = ""
        recalculate()
    }

    private func search(_ raw: String, asOrigin: Bool) async {
        let typed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !typed.isEmpty else { return }
        busy = true
        defer { busy = false }
        let request = MKLocalSearch.Request()
        request.naturalLanguageQuery = typed.contains("Hong Kong") || typed.contains(zh("香港")) ? typed : "\(typed), Hong Kong"
        request.region = MapState.hongKong
        request.resultTypes = [.pointOfInterest, .address]
        do {
            let response = try await MKLocalSearch(request: request).start()
            guard let item = response.mapItems.first else {
                notice = chinese ? (asOrigin ? zh("找不到起點") : zh("找不到終點")) : (asOrigin ? "Starting point not found" : "Destination not found")
                return
            }
            let name = item.name ?? typed
            if asOrigin {
                fromCoord = item.placemark.coordinate
                fromName = name
                fromQuery = name
            } else {
                toCoord = item.placemark.coordinate
                toName = name
                toQuery = name
            }
            notice = ""
            recalculate()
        } catch {
            notice = chinese ? (asOrigin ? zh("找不到起點") : zh("找不到終點")) : (asOrigin ? "Starting point not found" : "Destination not found")
        }
    }

    private func use(pin: WTMap.MapPin, asOrigin: Bool) {
        if asOrigin {
            fromCoord = pin.coordinate
            fromName = pin.title
            fromQuery = pin.title
        } else {
            toCoord = pin.coordinate
            toName = pin.title
            toQuery = pin.title
        }
        recalculate()
    }

    private func swap() {
        let originCoord = fromCoord
        let originName = fromName
        fromCoord = toCoord
        fromName = toName.isEmpty ? toQuery : toName
        fromQuery = fromName
        toCoord = originCoord
        toName = originName
        toQuery = originName
        recalculate()
    }

    private func recalculate() {
        guard let fromCoord, let toCoord else {
            journey = nil
            return
        }
        journey = MTRRouter.journey(from: fromCoord, to: toCoord)
        if journey == nil {
            notice = chinese ? zh("找不到地鐵路線") : "No MTR route"
        }
    }
}

@MainActor
private final class MTRLocator: NSObject, CLLocationManagerDelegate {
    private let manager = CLLocationManager()
    private var continuation: CheckedContinuation<CLLocation?, Never>?

    func locate() async -> CLLocation? {
        if continuation != nil { finish(nil) }
        let status = manager.authorizationStatus
        if status == .denied || status == .restricted { return nil }
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyHundredMeters
        return await withCheckedContinuation { continuation in
            self.continuation = continuation
            if status == .notDetermined {
                manager.requestWhenInUseAuthorization()
            } else {
                manager.requestLocation()
            }
        }
    }

    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        let status = manager.authorizationStatus
        Task { @MainActor in
            guard self.continuation != nil else { return }
            if status == .authorizedWhenInUse || status == .authorizedAlways {
                self.manager.requestLocation()
            } else if status == .denied || status == .restricted {
                self.finish(nil)
            }
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        let location = locations.last
        Task { @MainActor in self.finish(location) }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        _ = error
        Task { @MainActor in self.finish(nil) }
    }

    private func finish(_ location: CLLocation?) {
        continuation?.resume(returning: location)
        continuation = nil
    }
}
