import CoreLocation
import SwiftUI
import WTCore
import WTDesignSystem
import WTTransit

/// One way to reach a place: on foot, by MTR or by a KMB bus.
struct TravelOption: Identifiable, Equatable {
    enum Mode: Equatable {
        case walk(meters: Int)
        case mtr(MTRJourney)
        case bus(BusRide)
    }

    var mode: Mode
    var minutes: Int
    /// The next train or bus at the boarding stop, from the live feeds.
    var next: Departure?
    /// Adult Octopus fare in dollars.
    var fare: Double?

    var id: String {
        switch mode {
        case .walk: "walk"
        case .mtr: "mtr"
        case .bus: "bus"
        }
    }

    /// Straight lines through the stations, for the map; walking uses Apple's street route instead.
    func path(from origin: CLLocationCoordinate2D, to destination: CLLocationCoordinate2D) -> [CLLocationCoordinate2D] {
        guard case .mtr(let journey) = mode, let first = journey.rides.first else { return [] }
        return [origin, first.from.coordinate] + journey.rides.map(\.to.coordinate) + [destination]
    }
}

enum TravelPlanner {
    /// Trips shorter than this are always walked, so no MTR or bus is looked up.
    static let walkOnlyMeters: Double = 700

    /// MTR and KMB rides from here to there; the caller decides which beat walking.
    static func transit(from origin: CLLocationCoordinate2D, to destination: CLLocationCoordinate2D) async -> [TravelOption] {
        var options: [TravelOption] = []
        if let journey = MTRRouter.journey(from: origin, to: destination), !journey.rides.isEmpty {
            options.append(TravelOption(mode: .mtr(journey), minutes: journey.minutes))
        }
        // The first bus download can be slow; the sheet still shows MTR if buses aren't ready in time.
        _ = await withTaskGroup(of: Void.self) { group in
            group.addTask { await KMBDirectory.shared.prepare() }
            group.addTask { try? await Task.sleep(for: .seconds(8)) }
            await group.next()
            group.cancelAll()
        }
        if let ride = await KMBDirectory.shared.ride(from: origin, to: destination) {
            options.append(TravelOption(mode: .bus(ride), minutes: ride.minutes))
        }
        return await refreshLive(options)
    }

    /// Fetches the directories in the background, so the first trip someone opens doesn't wait on a download.
    static func warmUp() async {
        async let buses: Void = KMBDirectory.shared.prepare()
        async let fares: Void = MTRFares.shared.warmUp()
        _ = await (buses, fares)
    }

    /// Fresh next-departure times and fares for every option, fetched side by side.
    static func refreshLive(_ options: [TravelOption]) async -> [TravelOption] {
        await withTaskGroup(of: (Int, TravelOption).self) { group in
            for (index, option) in options.enumerated() {
                group.addTask { (index, await live(option)) }
            }
            var filled = options
            for await (index, option) in group { filled[index] = option }
            return filled
        }
    }

    /// Adds the next departure and the fare from the government's open data feeds.
    private static func live(_ option: TravelOption) async -> TravelOption {
        var option = option
        switch option.mode {
        case .mtr(let journey):
            guard let first = journey.rides.first else { break }
            async let next = MTRNextTrain.departure(line: first.line, station: first.from.id, to: first.to.id)
            async let fare = MTRFares.shared.octopusFare(from: journey.origin.id, to: journey.destination.id)
            // Keep the last known time if a refresh fails, rather than blanking it.
            option.next = await next ?? option.next
            option.fare = await fare ?? option.fare
        case .bus(let ride):
            option.next = await KMBDirectory.nextBus(for: ride) ?? option.next
        case .walk:
            break
        }
        return option
    }
}

/// Walk, MTR and bus side by side, fastest first; the picked one opens to show its steps.
struct TravelOptionsBlock: View {
    var options: [TravelOption]
    var selectedID: String
    var loading: Bool
    var chinese: Bool
    var onSelect: (TravelOption) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(chinese ? zh("前往方法") : "Ways to get there")
                .font(.footnote.weight(.semibold))
                .foregroundStyle(Theme.textSecondary)
                .accessibilityAddTraits(.isHeader)
            VStack(alignment: .leading, spacing: 0) {
                ForEach(Array(options.enumerated()), id: \.element.id) { index, option in
                    if index > 0 { Hairline() }
                    optionRow(option, fastest: index == 0 && options.count > 1)
                }
                if loading {
                    Hairline()
                    HStack(spacing: 8) {
                        ProgressView().controlSize(.small)
                        Text(chinese ? zh("正在查找港鐵和巴士…") : "Checking MTR and buses…")
                            .font(.footnote)
                            .foregroundStyle(Theme.textSecondary)
                    }
                    .padding(.vertical, 12)
                }
            }
            .padding(.horizontal, 14)
            .background(Theme.fill, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        }
    }

    private func optionRow(_ option: TravelOption, fastest: Bool) -> some View {
        let selected = option.id == selectedID
        return VStack(alignment: .leading, spacing: 0) {
            Button {
                UIImpactFeedbackGenerator(style: .light).impactOccurred()
                onSelect(option)
            } label: {
                HStack(spacing: 12) {
                    modeBadge(option)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(title(option))
                            .font(.subheadline.weight(.bold))
                            .foregroundStyle(Theme.textPrimary)
                            .lineLimit(1)
                        Text(detail(option))
                            .font(.footnote)
                            .foregroundStyle(Theme.textSecondary)
                            .lineLimit(1)
                        if let live = liveText(option) {
                            Text(live)
                                .font(.footnote.weight(.semibold))
                                .foregroundStyle(Theme.brandText)
                                .monospacedDigit()
                                .lineLimit(1)
                        }
                    }
                    Spacer(minLength: 8)
                    VStack(alignment: .trailing, spacing: 2) {
                        Text(chinese ? zh("\(option.minutes) 分鐘") : "\(option.minutes) min")
                            .font(.headline)
                            .foregroundStyle(selected ? Theme.brandText : Theme.textPrimary)
                            .monospacedDigit()
                        if fastest {
                            Text(chinese ? zh("最快") : "Fastest")
                                .font(.caption2.weight(.bold))
                                .foregroundStyle(Theme.brandText)
                        }
                    }
                }
                .padding(.vertical, 12)
                .contentShape(Rectangle())
            }
            .buttonStyle(SheetTap())
            .accessibilityAddTraits(selected ? .isSelected : [])
            if selected {
                steps(option)
                    .padding(.bottom, 10)
            }
        }
    }

    /// "Next train 3 min · $5.4" (adult Octopus), when the live feeds answered.
    private func liveText(_ option: TravelOption) -> String? {
        var parts: [String] = []
        if let next = option.next {
            let isTrain: Bool = if case .mtr = option.mode { true } else { false }
            if next.minutes <= 0 {
                parts.append(chinese ? zh(isTrain ? "列車即將到站" : "巴士即將到站") : (isTrain ? "Train arriving now" : "Bus arriving now"))
            } else if isTrain {
                parts.append(chinese ? zh("下一班車 \(next.minutes) 分鐘") : "Next train \(next.minutes) min")
            } else {
                parts.append(chinese ? zh("下一班巴士 \(next.minutes) 分鐘") : "Next bus \(next.minutes) min")
            }
            if next.delayed { parts.append(chinese ? zh("服務延誤") : "Delays") }
            if next.scheduled { parts.append(chinese ? zh("按時間表") : "Timetable") }
        }
        if let fare = option.fare, fare > 0 {
            parts.append(String(format: "$%.1f", fare))
        }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    private func modeBadge(_ option: TravelOption) -> some View {
        let (symbol, fill): (String, Color) = switch option.mode {
        case .walk: ("figure.walk", Theme.textPrimary)
        case .mtr(let journey): ("tram.fill", journey.rides.first.map { lineColor($0.line) } ?? Self.mtrRed)
        case .bus: ("bus.fill", Self.kmbRed)
        }
        return Image(systemName: symbol)
            .font(.system(size: 14, weight: .bold))
            .foregroundStyle(Theme.surface)
            .frame(width: 32, height: 32)
            .background(fill, in: Circle())
            .accessibilityHidden(true)
    }

    private func title(_ option: TravelOption) -> String {
        switch option.mode {
        case .walk:
            return chinese ? zh("步行") : "Walk"
        case .mtr(let journey):
            let lines = journey.rides.map { chinese ? zh($0.line.nameZh) : "\($0.line.nameEn) line" }
            return (chinese ? zh("港鐵 · ") : "MTR · ") + lines.joined(separator: " → ")
        case .bus(let ride):
            return chinese ? zh("九巴 \(ride.route)") : "KMB \(ride.route)"
        }
    }

    private func detail(_ option: TravelOption) -> String {
        switch option.mode {
        case .walk(let meters):
            return meters >= 1_000 ? String(format: "%.1f km", Double(meters) / 1_000) : "\(meters) m"
        case .mtr(let journey):
            let stops = journey.rides.reduce(0) { $0 + $1.stops }
            let route = "\(name(journey.origin)) → \(name(journey.destination))"
            return chinese ? zh("\(route) · \(stops) 個站") : "\(route) · \(stops) stops"
        case .bus(let ride):
            let towards = chinese ? zh(ride.towardsZh) : ride.towardsEn
            let direction = towards.isEmpty ? (chinese ? zh("循環線") : "Circular") : (chinese ? zh("往\(towards)") : "Towards \(towards)")
            return chinese ? zh("\(direction) · \(ride.stops) 個站") : "\(direction) · \(ride.stops) stops"
        }
    }

    @ViewBuilder
    private func steps(_ option: TravelOption) -> some View {
        switch option.mode {
        case .walk:
            walkStep(chinese ? zh("沿地圖上的藍線步行") : "Follow the blue line on the map")
        case .mtr(let journey):
            VStack(alignment: .leading, spacing: 0) {
                if journey.accessMinutes > 0 {
                    walkStep(chinese ? zh("步行 \(journey.accessMinutes) 分鐘到\(name(journey.origin))站") : "Walk \(journey.accessMinutes) min to \(name(journey.origin))")
                }
                ForEach(journey.rides) { ride in
                    rideStep(
                        color: lineColor(ride.line),
                        from: name(ride.from),
                        badge: ride.line.rawValue,
                        line: chinese ? zh(ride.line.nameZh) : "\(ride.line.nameEn) line",
                        info: chinese ? zh("\(ride.stops) 個站，約 \(ride.minutes) 分鐘") : "\(ride.stops) stops, about \(ride.minutes) min",
                        to: name(ride.to)
                    )
                }
                if journey.egressMinutes > 0 {
                    walkStep(chinese ? zh("步行 \(journey.egressMinutes) 分鐘到目的地") : "Walk \(journey.egressMinutes) min to the place")
                }
            }
        case .bus(let ride):
            VStack(alignment: .leading, spacing: 0) {
                walkStep(chinese ? zh("步行 \(ride.walkToStopMeters) 米到\(zh(ride.fromZh))站") : "Walk \(ride.walkToStopMeters) m to \(ride.fromEn)")
                rideStep(
                    color: Self.kmbRed,
                    from: chinese ? zh(ride.fromZh) : ride.fromEn,
                    badge: ride.route,
                    line: chinese ? zh("九巴") : "KMB",
                    info: chinese ? zh("\(ride.stops) 個站") : "\(ride.stops) stops",
                    to: chinese ? zh(ride.toZh) : ride.toEn
                )
                walkStep(chinese ? zh("下車後步行 \(ride.walkFromStopMeters) 米到目的地") : "Walk \(ride.walkFromStopMeters) m to the place")
            }
        }
    }

    private func rideStep(color: Color, from: String, badge: String, line: String, info: String, to: String) -> some View {
        HStack(alignment: .top, spacing: 12) {
            VStack(spacing: 0) {
                Circle().stroke(color, lineWidth: 3).frame(width: 12, height: 12)
                Rectangle().fill(color).frame(width: 4).frame(maxHeight: .infinity)
                Circle().stroke(color, lineWidth: 3).frame(width: 12, height: 12)
            }
            .frame(width: 16)
            VStack(alignment: .leading, spacing: 6) {
                Text(from)
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(Theme.textPrimary)
                HStack(spacing: 6) {
                    Text(badge)
                        .font(.caption2.weight(.heavy))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 6)
                        .frame(height: 20)
                        .background(color, in: RoundedRectangle(cornerRadius: 5, style: .continuous))
                    Text(line)
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(Theme.textPrimary)
                }
                Text(info)
                    .font(.footnote)
                    .foregroundStyle(Theme.textSecondary)
                    .monospacedDigit()
                Text(to)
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

    private func name(_ station: MTRStation) -> String {
        chinese ? zh(station.nameZh) : station.nameEn
    }

    private static let mtrRed = Color(hex: 0xE2231A)
    private static let kmbRed = Color(hex: 0xD71920)
}
