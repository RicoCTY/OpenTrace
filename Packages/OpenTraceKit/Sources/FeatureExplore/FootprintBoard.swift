import CoreLocation
import SwiftUI
import UIKit
import WTCore
import WTDesignSystem
import WTMap
import WTPersistence

struct DistrictMark: Identifiable, Equatable {
    var id: String
    var name: String
    var visited: Bool
    var cellCount: Int
    var exploredCells: Int

    var fraction: Double {
        cellCount > 0 ? min(1, Double(exploredCells) / Double(cellCount)) : 0
    }
}

public enum FootprintSummary {
    /// Share of Hong Kong walked so far, read from the local database. Touches disk, so call it off the main actor.
    public static func exploredFraction() -> Double {
        FootprintStory.fraction(of: FootprintStory.load(chinese: false).marks)
    }
}

enum FootprintStory {
    static func load(chinese: Bool) -> (marks: [DistrictMark], cells: Set<String>, areas: [FootprintArea]) {
        guard let database = try? AppDatabase.live() else {
            return (fallback(chinese: chinese), [], [])
        }
        let cells = Set((try? database.visitedCellHashes()) ?? [])
        let stored = (try? database.districtsWithProgress()) ?? []
        let marks = stored.isEmpty ? fallback(chinese: chinese) : stored.map { area in
            DistrictMark(
                id: area.id,
                name: chinese ? zh(area.nameZh) : area.nameEn,
                visited: area.exploredCells > 0,
                cellCount: area.cellCount,
                exploredCells: area.exploredCells
            )
        }
        let areas = stored.map { area in
            FootprintArea(
                id: area.id,
                rings: rings(fromGeoJSON: area.geomJSON),
                fraction: area.cellCount > 0 ? min(1, Double(area.exploredCells) / Double(area.cellCount)) : 0
            )
        }
        return (marks, cells, areas.filter { !$0.rings.isEmpty })
    }

    /// Outer rings of a GeoJSON Polygon or MultiPolygon; holes are left out.
    static func rings(fromGeoJSON json: String) -> [[CLLocationCoordinate2D]] {
        guard let data = json.data(using: .utf8),
              let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let type = object["type"] as? String else { return [] }
        let polygons: [Any]
        switch type {
        case "Polygon": polygons = [object["coordinates"] as Any]
        case "MultiPolygon": polygons = object["coordinates"] as? [Any] ?? []
        default: return []
        }
        return polygons.compactMap { polygon in
            guard let outer = (polygon as? [[[Double]]])?.first else { return nil }
            let ring = outer.compactMap { pair in
                pair.count >= 2 ? CLLocationCoordinate2D(latitude: pair[1], longitude: pair[0]) : nil
            }
            return ring.count > 2 ? ring : nil
        }
    }

    static func fraction(of marks: [DistrictMark]) -> Double {
        let total = marks.reduce(0) { $0 + $1.cellCount }
        guard total > 0 else { return 0 }
        let walked = marks.reduce(0) { $0 + min($1.cellCount, $1.exploredCells) }
        return min(1, Double(walked) / Double(total))
    }

    static func percent(_ fraction: Double) -> Int {
        Int((fraction * 100).rounded())
    }

    static func line(percent: Int, chinese: Bool) -> String {
        switch percent {
        case 0:
            return chinese ? zh("香港還沒有你的足跡") : "Hong Kong is still a blank page"
        case 1..<10:
            return chinese ? zh("剛剛踏出第一步") : "First steps on the map"
        case 10..<30:
            return chinese ? zh("開始熟悉這座城市") : "The city is getting familiar"
        case 30..<60:
            return chinese ? zh("半個香港還在等你") : "Half of Hong Kong is still waiting"
        case 60..<90:
            return chinese ? zh("你已經很熟悉香港") : "Local mode"
        default:
            return chinese ? zh("幾乎走遍香港") : "Almost everywhere"
        }
    }

    private static func fallback(chinese: Bool) -> [DistrictMark] {
        [
            ("CW", "Central and Western", zh("中西區")), ("WC", "Wan Chai", zh("灣仔")), ("E", "Eastern", zh("東區")),
            ("S", "Southern", zh("南區")), ("YTM", "Yau Tsim Mong", zh("油尖旺")), ("SSP", "Sham Shui Po", zh("深水埗")),
            ("KC", "Kowloon City", zh("九龍城")), ("WTS", "Wong Tai Sin", zh("黃大仙")), ("KT", "Kwun Tong", zh("觀塘")),
            ("KTS", "Kwai Tsing", zh("葵青")), ("TW", "Tsuen Wan", zh("荃灣")), ("TM", "Tuen Mun", zh("屯門")),
            ("YL", "Yuen Long", zh("元朗")), ("N", "North", zh("北區")), ("TP", "Tai Po", zh("大埔")),
            ("ST", "Sha Tin", zh("沙田")), ("SK", "Sai Kung", zh("西貢")), ("IS", "Islands", zh("離島")),
        ].map { code, english, chineseName in
            DistrictMark(id: code, name: chinese ? chineseName : english, visited: false, cellCount: 1000, exploredCells: 0)
        }
    }
}

/// The footprint sheet, in the map sheet's grey blocks: how much is explored, each district, and sharing.
struct FootprintBoard: View {
    var marks: [DistrictMark]
    var fraction: Double
    var chinese: Bool
    var onShare: () -> Void
    var onSelectDistrict: (DistrictMark) -> Void

    private var percent: Int { FootprintStory.percent(fraction) }
    /// Any walking at all reads as a start, never as "0%".
    private var percentText: String { percent == 0 && fraction > 0 ? "<1%" : "\(percent)%" }
    private var visitedCount: Int { marks.filter(\.visited).count }
    private var ordered: [DistrictMark] {
        marks.sorted { $0.fraction == $1.fraction ? $0.name < $1.name : $0.fraction > $1.fraction }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            summary
            Text(chinese ? zh("十八區") : "Districts")
                .font(.footnote.weight(.semibold))
                .foregroundStyle(Theme.textSecondary)
                .padding(.top, 4)
                .accessibilityAddTraits(.isHeader)
            VStack(spacing: 0) {
                ForEach(Array(ordered.enumerated()), id: \.element.id) { index, mark in
                    if index > 0 { Hairline() }
                    districtRow(mark)
                }
            }
            .padding(.horizontal, 14)
            .background(Theme.fill, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            Button(action: onShare) {
                HStack(spacing: 10) {
                    Image(systemName: "square.and.arrow.up")
                        .font(.subheadline.weight(.semibold))
                        .frame(width: 20)
                    Text(chinese ? zh("分享足跡") : "Share my footprint")
                        .font(.subheadline.weight(.semibold))
                    Spacer(minLength: 0)
                    Image(systemName: "chevron.right")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(Theme.textSecondary)
                }
                .foregroundStyle(Theme.brandText)
                .padding(.horizontal, 14)
                .frame(height: 48)
                .background(Theme.fill, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            }
            .buttonStyle(SheetTap())
            .accessibilityHint(chinese ? zh("分享一張探索香港的圖片") : "Shares a picture of how much of Hong Kong you have explored")
        }
    }

    private var summary: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(percentText)
                    .font(.system(size: 34, weight: .heavy))
                    .foregroundStyle(Theme.textPrimary)
                    .monospacedDigit()
                Text(chinese ? zh("已探索") : "explored")
                    .font(.subheadline)
                    .foregroundStyle(Theme.textSecondary)
                Spacer(minLength: 8)
                Text(chinese ? zh("\(visitedCount)/18 區") : "\(visitedCount)/18 districts")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Theme.textPrimary)
                    .monospacedDigit()
            }
            progressBar(fraction, height: 8)
            Text(FootprintStory.line(percent: max(percent, fraction > 0 ? 1 : 0), chinese: chinese))
                .font(.subheadline)
                .foregroundStyle(Theme.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 14) {
                legend(chinese ? zh("已走過") : "Walked", filled: true)
                legend(chinese ? zh("未解鎖") : "Still locked", filled: false)
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.fill, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .accessibilityElement(children: .combine)
        .accessibilityLabel(chinese ? zh("探索了香港 \(percent)%，18 區之中已到訪 \(visitedCount) 區") : "\(percent) percent of Hong Kong, \(visitedCount) of 18 districts")
    }

    /// The map key: blue cells are walked, the white haze is still locked.
    private func legend(_ title: String, filled: Bool) -> some View {
        HStack(spacing: 6) {
            RoundedRectangle(cornerRadius: 3, style: .continuous)
                .fill(filled ? Theme.brand.opacity(0.55) : Theme.surface)
                .overlay(RoundedRectangle(cornerRadius: 3, style: .continuous).stroke(filled ? Theme.brand : Theme.stroke, lineWidth: 1))
                .frame(width: 14, height: 14)
            Text(title)
                .font(.caption.weight(.semibold))
                .foregroundStyle(Theme.textSecondary)
        }
    }

    private func districtRow(_ mark: DistrictMark) -> some View {
        let share = FootprintStory.percent(mark.fraction)
        return Button { onSelectDistrict(mark) } label: {
            HStack(spacing: 12) {
                Image(systemName: mark.visited ? "checkmark.circle.fill" : "circle")
                    .font(.body.weight(.semibold))
                    .foregroundStyle(mark.visited ? Theme.brandText : Theme.textSecondary)
                    .frame(width: 22)
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text(mark.name)
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(Theme.textPrimary)
                            .lineLimit(1)
                        Spacer(minLength: 8)
                        Text(mark.visited && share == 0 ? "<1%" : "\(share)%")
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(mark.visited ? Theme.brandText : Theme.textSecondary)
                            .monospacedDigit()
                    }
                    if mark.visited { progressBar(mark.fraction, height: 4) }
                }
            }
            .padding(.vertical, 12)
            .contentShape(Rectangle())
        }
        .buttonStyle(SheetTap())
        .accessibilityLabel(mark.visited
            ? (chinese ? zh("\(mark.name)，已探索 \(share)%") : "\(mark.name), \(share) percent explored")
            : (chinese ? zh("\(mark.name)，尚未到訪") : "\(mark.name), not yet"))
        .accessibilityHint(chinese ? zh("在地圖上顯示這一區") : "Shows this district on the map")
    }

    private func progressBar(_ value: Double, height: CGFloat) -> some View {
        Capsule()
            .fill(Theme.surface)
            .frame(height: height)
            .overlay(alignment: .leading) {
                GeometryReader { geo in
                    Capsule()
                        .fill(Theme.brand)
                        .frame(width: value > 0 ? max(height, geo.size.width * value) : 0)
                }
            }
            .clipShape(Capsule())
            .accessibilityHidden(true)
    }
}

struct FootprintPoster: View {
    var marks: [DistrictMark]
    var fraction: Double
    var chinese: Bool

    private var percent: Int { FootprintStory.percent(fraction) }

    var body: some View {
        VStack(alignment: .leading, spacing: 22) {
            Text("OpenTrace")
                .font(.subheadline.weight(.heavy))
                .foregroundStyle(Color(hex: 0x0F1419))
            Text("\(percent)%")
                .font(.system(size: 72, weight: .heavy))
                .foregroundStyle(Color(hex: 0x0F1419))
                .monospacedDigit()
            Text(FootprintStory.line(percent: percent, chinese: chinese))
                .font(.title2.weight(.heavy))
                .foregroundStyle(Color(hex: 0x0F1419))
                .fixedSize(horizontal: false, vertical: true)
            Text(chinese ? zh("我探索了香港") : "I've explored Hong Kong")
                .font(.body)
                .foregroundStyle(Color(hex: 0x536471))

            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 3), spacing: 8) {
                ForEach(marks) { mark in
                    Text(mark.name)
                        .font(.caption.weight(.semibold))
                        .lineLimit(1)
                        .minimumScaleFactor(0.6)
                        .frame(maxWidth: .infinity)
                        .frame(height: 36)
                        .foregroundStyle(mark.visited ? Color.white : Color(hex: 0x536471))
                        .background(mark.visited ? Color(hex: 0x0F1419) : Color(hex: 0xEFF3F4), in: Capsule())
                }
            }

            Spacer(minLength: 0)
            Text(dateLine)
                .font(.caption.weight(.semibold))
                .foregroundStyle(Color(hex: 0x536471))
        }
        .padding(28)
        .frame(width: 360, height: 640, alignment: .topLeading)
        .background(Color.white)
        .environment(\.colorScheme, .light)
    }

    private var dateLine: String {
        let formatted = Self.dateFormatter.string(from: Date())
        return chinese ? zh("\(formatted) · 香港") : "\(formatted) · Hong Kong"
    }

    private static let dateFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateStyle = .medium
        formatter.timeStyle = .none
        return formatter
    }()
}

struct ActivityShare: UIViewControllerRepresentable {
    var items: [Any]

    func makeUIViewController(context: Context) -> UIActivityViewController {
        let controller = UIActivityViewController(activityItems: items, applicationActivities: nil)
        controller.popoverPresentationController?.sourceView = controller.view
        return controller
    }

    func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}
