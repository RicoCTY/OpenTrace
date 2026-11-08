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
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .center, spacing: 10) {
                VStack(alignment: .leading, spacing: 0) {
                    fromRow
                    Rectangle().fill(Theme.separator).frame(height: 1).padding(.leading, 26)
                    toRow
                }
                Button(action: swap) {
                    Image(systemName: "arrow.up.arrow.down")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Theme.textPrimary)
                        .frame(width: 36, height: 36)
                        .background(Theme.surface, in: Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(chinese ? zh("對調起點和終點") : "Swap start and destination")
            }
            .padding(12)
            .background(Theme.background, in: RoundedRectangle(cornerRadius: 22, style: .continuous))

            if let selectedPin {
                HStack(spacing: 16) {
                    if fromCoord == nil {
                        Button {
                            use(pin: selectedPin, asOrigin: true)
                        } label: {
                            Text(chinese ? zh("以\(selectedPin.title)作為起點") : "Use \(selectedPin.title) as the start")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(Theme.brandText)
                        }
                        .buttonStyle(.plain)
                    }
                    if toCoord == nil {
                        Button {
                            use(pin: selectedPin, asOrigin: false)
                        } label: {
                            Text(chinese ? zh("以\(selectedPin.title)作為終點") : "Use \(selectedPin.title) as the destination")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(Theme.brandText)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }

            if busy {
                HStack(spacing: 8) {
                    ProgressView().controlSize(.small)
                    Text(chinese ? zh("正在計算最快路線…") : "Finding the fastest route…")
                        .font(.subheadline)
                        .foregroundStyle(Theme.textSecondary)
                }
            } else if let journey {
                journeyCard(journey)
            } else if !notice.isEmpty {
                Text(notice)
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

    private var fromRow: some View {
        HStack(spacing: 10) {
            Circle().fill(Theme.textPrimary).frame(width: 8, height: 8)
            TextField(chinese ? zh("輸入起點") : "Starting point", text: $fromQuery)
                .font(.body)
                .foregroundStyle(Theme.textPrimary)
                .focused($fromFocused)
                .submitLabel(.search)
                .onSubmit { Task { await search(fromQuery, asOrigin: true) } }
            Button {
                Task { await useMyLocation() }
            } label: {
                Image(systemName: "location.fill")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Theme.brand)
                    .frame(width: 28, height: 28)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(chinese ? zh("使用我的位置") : "Use my location")
        }
        .frame(height: 40)
        .accessibilityElement(children: .contain)
    }

    private var toRow: some View {
        HStack(spacing: 10) {
            RoundedRectangle(cornerRadius: 1).fill(Theme.brand).frame(width: 8, height: 8)
            TextField(chinese ? zh("輸入終點") : "Destination", text: $toQuery)
                .font(.body)
                .foregroundStyle(Theme.textPrimary)
                .focused($toFocused)
                .submitLabel(.search)
                .onSubmit { Task { await search(toQuery, asOrigin: false) } }
        }
        .frame(height: 40)
    }

    private func journeyCard(_ journey: MTRJourney) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(chinese ? zh("\(journey.minutes) 分鐘") : "\(journey.minutes) min")
                    .font(.title3.bold())
                    .foregroundStyle(Theme.textPrimary)
                    .monospacedDigit()
                Text(transferText(journey.interchanges))
                    .font(.subheadline)
                    .foregroundStyle(Theme.textSecondary)
            }
            Text(endpointLine(journey))
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(Theme.textPrimary)
            if journey.rides.isEmpty {
                Text(chinese ? zh("兩個地點最近的車站都是\(name(journey.origin))站，步行即可。") : "Both places are nearest \(name(journey.origin)). Just walk.")
                    .font(.subheadline)
                    .foregroundStyle(Theme.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if journey.accessMinutes > 0 {
                walkLine(chinese ? zh("步行 \(journey.accessMinutes) 分鐘前往\(name(journey.origin))站") : "Walk \(journey.accessMinutes) min to \(name(journey.origin))")
            }
            ForEach(journey.rides) { ride in
                rideRow(ride)
            }
            if journey.egressMinutes > 0 {
                walkLine(chinese ? zh("步行 \(journey.egressMinutes) 分鐘前往目的地") : "Walk \(journey.egressMinutes) min to the destination")
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.background, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
    }

    private func rideRow(_ ride: MTRRide) -> some View {
        HStack(alignment: .top, spacing: 10) {
            RoundedRectangle(cornerRadius: 2)
                .fill(Color(hex: UInt32(ride.line.colorHex, radix: 16) ?? 0x2F6FED))
                .frame(width: 4)
            VStack(alignment: .leading, spacing: 2) {
                Text(chinese ? zh(ride.line.nameZh) : ride.line.nameEn)
                    .font(.caption.weight(.bold))
                    .foregroundStyle(Theme.textSecondary)
                Text("\(name(ride.from)) → \(name(ride.to))")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Theme.textPrimary)
                Text(chinese ? zh("\(ride.stops) 個站 · \(ride.minutes) 分鐘") : "\(ride.stops) stops · \(ride.minutes) min")
                    .font(.caption)
                    .foregroundStyle(Theme.textSecondary)
                    .monospacedDigit()
            }
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    private func walkLine(_ text: String) -> some View {
        Text(text)
            .font(.subheadline)
            .foregroundStyle(Theme.textSecondary)
    }

    private func endpointLine(_ journey: MTRJourney) -> String {
        chinese ? zh("\(name(journey.origin)) 站 → \(name(journey.destination)) 站") : "\(name(journey.origin)) → \(name(journey.destination))"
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
