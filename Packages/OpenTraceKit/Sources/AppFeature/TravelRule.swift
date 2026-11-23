import CoreLocation
import Foundation
import WTCore
import WTTransit

/// A short hop stays a walk; a longer one gets real MTR and KMB suggestions instead of a walk
/// nobody would take. "Walk only" trips stretch the walking limit to 5 km.
enum TravelRule {
    static let walkLimitMeters: Double = 5_000

    /// What the trip brief allows for getting around.
    struct Modes: Equatable {
        var walkOnly = false
        var bus = true
        var mtr = true

        init(walkOnly: Bool = false, bus: Bool = true, mtr: Bool = true) {
            self.walkOnly = walkOnly
            self.bus = bus
            self.mtr = mtr
        }

        init(brief: PlanBrief) {
            walkOnly = brief.isSelected(.transport, "walk")
            let picksBus = brief.isSelected(.transport, "bus")
            let picksMTR = brief.isSelected(.transport, "mtr")
            bus = !brief.isSelected(.motion, "car") && (picksBus || !picksMTR)
            mtr = picksMTR || !picksBus
        }

        var walkLimitMeters: Double { walkOnly ? TravelRule.walkLimitMeters : 1_500 }
    }

    struct Result {
        var plan: Itinerary
        /// Plain sentences for the chat reply saying how the route is travelled.
        var note: String
    }

    static func apply(to plan: Itinerary, from origin: CLLocationCoordinate2D?, chinese: Bool, modes: Modes = Modes()) async -> Result {
        var plan = plan
        var sentences: [String] = []
        let walkLimitMeters = modes.walkLimitMeters
        var busReady = false

        func ensureBuses() async {
            guard !busReady else { return }
            busReady = true
            // A first download can be slow; plans still get MTR advice if buses aren't ready in time.
            _ = await withTaskGroup(of: Void.self) { group in
                group.addTask { await KMBDirectory.shared.prepare() }
                group.addTask { try? await Task.sleep(for: .seconds(8)) }
                await group.next()
                group.cancelAll()
            }
        }

        var legs: [ItineraryLeg] = []
        for (index, (from, to)) in zip(plan.stops, plan.stops.dropFirst()).enumerated() {
            let meters = GeoMath.distanceMeters(fromLat: from.latitude, fromLon: from.longitude, toLat: to.latitude, toLon: to.longitude)
            let existing = index < plan.legs.count ? plan.legs[index] : nil
            if meters <= walkLimitMeters {
                legs.append(walkLeg(from: from, to: to, meters: meters, instruction: existing?.mode == "walk" ? existing?.instruction ?? "" : ""))
                continue
            }
            if modes.bus { await ensureBuses() }
            let options = await transitOptions(from: from.coordinate, to: to.coordinate, modes: modes, chinese: chinese)
            // A ride that is no quicker than a short walk isn't worth taking.
            let walk = walkLeg(from: from, to: to, meters: meters, instruction: "")
            if meters <= 3_000, (options.first?.minutes ?? .max) >= walk.minutes {
                legs.append(walk)
                continue
            }
            legs.append(transitLeg(from: from, to: to, meters: meters, options: options, chinese: chinese))
            sentences.append(farSentence(from: name(from, chinese), to: name(to, chinese), meters: meters, options: options, chinese: chinese))
        }
        plan.legs = legs

        if let origin, let first = plan.stops.first {
            let meters = GeoMath.distanceMeters(fromLat: origin.latitude, fromLon: origin.longitude, toLat: first.latitude, toLon: first.longitude)
            if meters > walkLimitMeters {
                if modes.bus { await ensureBuses() }
                let here = chinese ? zh("你的位置") : "where you are"
                let options = await transitOptions(from: origin, to: first.coordinate, modes: modes, chinese: chinese)
                let line = startSentence(to: name(first, chinese), meters: meters, options: options, chinese: chinese)
                sentences.insert(line, at: 0)
                plan.safetyNotes.insert(line, at: 0)
                plan.safetyNotes = Array(plan.safetyNotes.prefix(4))
            }
        }

        if sentences.isEmpty {
            sentences.append(chinese
                ? zh("每個站點之間都很近，全程可以步行。")
                : "Every stop is a short walk from the next, so you can walk the whole way.")
        }
        return Result(plan: plan, note: sentences.joined(separator: "\n"))
    }

    // MARK: Legs

    private static func walkLeg(from: ItineraryStop, to: ItineraryStop, meters: Double, instruction: String) -> ItineraryLeg {
        ItineraryLeg(
            id: "\(from.id)-\(to.id)",
            mode: "walk",
            instruction: instruction,
            minutes: max(3, Int((meters * 1.3 / 75).rounded())),
            distanceMeters: Int((meters * 1.3).rounded()),
            fromName: from.nameEn,
            toName: to.nameEn
        )
    }

    private static func transitLeg(from: ItineraryStop, to: ItineraryStop, meters: Double, options: [TransitOption], chinese: Bool) -> ItineraryLeg {
        let best = options.first
        return ItineraryLeg(
            id: "\(from.id)-\(to.id)",
            mode: best?.mode ?? "mtr",
            instruction: best.map { "\($0.title) · \($0.detail)" }
                ?? (chinese ? zh("太遠不宜步行，請乘港鐵或巴士") : "Too far to walk. Take the MTR or a bus."),
            minutes: best?.minutes ?? max(15, Int(meters / 400)),
            distanceMeters: Int(meters.rounded()),
            lineCode: best?.lineCode,
            lineColorHex: best?.lineColorHex,
            fromName: from.nameEn,
            toName: to.nameEn,
            options: options.isEmpty ? nil : options
        )
    }

    // MARK: Options

    private static func transitOptions(from: CLLocationCoordinate2D, to: CLLocationCoordinate2D, modes: Modes, chinese: Bool) async -> [TransitOption] {
        var options: [TransitOption] = []
        if modes.mtr, let journey = MTRRouter.journey(from: from, to: to), !journey.rides.isEmpty {
            options.append(mtrOption(journey, chinese: chinese))
        }
        if modes.bus, let ride = await KMBDirectory.shared.ride(from: from, to: to) {
            options.append(busOption(ride, chinese: chinese))
        }
        return options.sorted { $0.minutes < $1.minutes }
    }

    private static func mtrOption(_ journey: MTRJourney, chinese: Bool) -> TransitOption {
        func station(_ s: MTRStation) -> String { chinese ? zh(s.nameZh) : s.nameEn }
        func line(_ l: MTRLine) -> String { chinese ? zh(l.nameZh) : "\(l.nameEn) line" }
        let first = journey.rides[0]
        let title = journey.rides.map { line($0.line) }.joined(separator: " → ")
        let stopCount = journey.rides.reduce(0) { $0 + $1.stops }
        let detail = chinese
            ? zh("\(station(journey.origin)) → \(station(journey.destination)) · \(stopCount) 個站")
            : "\(station(journey.origin)) → \(station(journey.destination)) · \(stopCount) stops"
        var sentence: String
        if chinese {
            sentence = zh("乘搭\(line(first.line))由\(station(first.from))到\(station(first.to))")
            for ride in journey.rides.dropFirst() {
                sentence += zh("，再轉\(line(ride.line))到\(station(ride.to))")
            }
        } else {
            sentence = "the \(line(first.line)) from \(station(first.from)) to \(station(first.to))"
            for ride in journey.rides.dropFirst() {
                sentence += ", then the \(line(ride.line)) to \(station(ride.to))"
            }
        }
        // Some places are far from any station, e.g. Stanley from Ocean Park.
        var detailText = detail
        if journey.egressMinutes > 20 {
            let km = String(format: "%.1f", Double(journey.egressMinutes) * 75 / 1_000)
            sentence += chinese ? zh("，之後約 \(km) 公里可轉乘巴士或的士") : ", then about \(km) km more by bus or taxi"
            detailText += chinese ? zh(" · 尚餘約 \(km) 公里") : " · \(km) km still to go"
        }
        return TransitOption(
            id: "mtr-\(journey.origin.id)-\(journey.destination.id)",
            mode: "mtr",
            title: chinese ? zh("港鐵 · \(title)") : "MTR · \(title)",
            detail: detailText,
            sentence: sentence,
            minutes: journey.minutes,
            lineCode: first.line.rawValue,
            lineColorHex: first.line.colorHex
        )
    }

    private static func busOption(_ ride: BusRide, chinese: Bool) -> TransitOption {
        let from = chinese ? zh(ride.fromZh) : ride.fromEn
        let to = chinese ? zh(ride.toZh) : ride.toEn
        let towards = chinese ? zh(ride.towardsZh) : ride.towardsEn
        let direction = towards.isEmpty
            ? (chinese ? zh("循環線") : "circular")
            : (chinese ? zh("往\(towards)") : "towards \(towards)")
        return TransitOption(
            id: "kmb-\(ride.route)-\(ride.fromEn)-\(ride.toEn)",
            mode: "bus",
            title: chinese ? zh("九巴 \(ride.route) · \(direction)") : "KMB \(ride.route) · \(direction)",
            detail: chinese ? zh("\(from) → \(to) · \(ride.stops) 個站") : "\(from) → \(to) · \(ride.stops) stops",
            sentence: chinese ? zh("九巴 \(ride.route) 由\(from)到\(to)") : "KMB bus \(ride.route) from \(from) to \(to)",
            minutes: ride.minutes
        )
    }

    // MARK: Text

    private static func farSentence(from: String, to: String, meters: Double, options: [TransitOption], chinese: Bool) -> String {
        let km = String(format: "%.1f", meters / 1_000)
        guard let first = options.first else {
            return chinese
                ? zh("\(from)到\(to)約 \(km) 公里，太遠不宜步行，請乘港鐵或巴士。")
                : "\(from) to \(to) is \(km) km, too far to walk. Take the MTR or a bus."
        }
        let alternative = options.dropFirst().first
        if chinese {
            return zh("\(from)到\(to)約 \(km) 公里，建議\(first.sentence)") + (alternative.map { zh("，或\($0.sentence)") } ?? "") + "。"
        }
        return "\(from) to \(to) is \(km) km. Take \(first.sentence)" + (alternative.map { ", or \($0.sentence)" } ?? "") + "."
    }

    private static func startSentence(to first: String, meters: Double, options: [TransitOption], chinese: Bool) -> String {
        let km = String(format: "%.0f", meters / 1_000)
        guard let best = options.first else {
            return chinese
                ? zh("你距離\(first)約 \(km) 公里，請先乘港鐵或巴士前往。")
                : "You're about \(km) km from \(first). Take the MTR or a bus there first."
        }
        let alternative = options.dropFirst().first
        if chinese {
            return zh("你距離\(first)約 \(km) 公里，先\(best.sentence)") + (alternative.map { zh("，或\($0.sentence)") } ?? "") + "。"
        }
        return "You're about \(km) km from \(first). Get there on \(best.sentence)" + (alternative.map { ", or \($0.sentence)" } ?? "") + "."
    }

    private static func name(_ stop: ItineraryStop, _ chinese: Bool) -> String {
        RouteText.stopName(stop, chinese: chinese)
    }
}

private extension ItineraryStop {
    var coordinate: CLLocationCoordinate2D { CLLocationCoordinate2D(latitude: latitude, longitude: longitude) }
}
