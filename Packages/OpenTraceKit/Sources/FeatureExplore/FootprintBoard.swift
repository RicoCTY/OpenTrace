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
    /// English name, used to find a photo of the district.
    var nameEn: String
    /// Middle of the district's outline, for its photo.
    var latitude: Double
    var longitude: Double
    /// The district's fixed photo from the offline database.
    var photo: PhotoRef?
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
        let photos = (try? database.areaPhotos()) ?? [:]
        let marks = stored.isEmpty ? fallback(chinese: chinese) : stored.map { area in
            let center = center(of: rings(fromGeoJSON: area.geomJSON))
            return DistrictMark(
                id: area.id,
                name: chinese ? zh(area.nameZh) : area.nameEn,
                nameEn: area.nameEn,
                latitude: center.latitude,
                longitude: center.longitude,
                photo: photos[area.id],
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

    /// The middle of the largest ring's bounding box; Hong Kong's centre when there is no outline.
    static func center(of rings: [[CLLocationCoordinate2D]]) -> CLLocationCoordinate2D {
        guard let ring = rings.max(by: { $0.count < $1.count }),
              let minLat = ring.map(\.latitude).min(), let maxLat = ring.map(\.latitude).max(),
              let minLon = ring.map(\.longitude).min(), let maxLon = ring.map(\.longitude).max() else {
            return CLLocationCoordinate2D(latitude: 22.33, longitude: 114.16)
        }
        return CLLocationCoordinate2D(latitude: (minLat + maxLat) / 2, longitude: (minLon + maxLon) / 2)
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

    private static func fallback(chinese: Bool) -> [DistrictMark] {
        [
            ("CW", "Central and Western", zh("中西區")), ("WC", "Wan Chai", zh("灣仔")), ("E", "Eastern", zh("東區")),
            ("S", "Southern", zh("南區")), ("YTM", "Yau Tsim Mong", zh("油尖旺")), ("SSP", "Sham Shui Po", zh("深水埗")),
            ("KC", "Kowloon City", zh("九龍城")), ("WTS", "Wong Tai Sin", zh("黃大仙")), ("KT", "Kwun Tong", zh("觀塘")),
            ("KTS", "Kwai Tsing", zh("葵青")), ("TW", "Tsuen Wan", zh("荃灣")), ("TM", "Tuen Mun", zh("屯門")),
            ("YL", "Yuen Long", zh("元朗")), ("N", "North", zh("北區")), ("TP", "Tai Po", zh("大埔")),
            ("ST", "Sha Tin", zh("沙田")), ("SK", "Sai Kung", zh("西貢")), ("IS", "Islands", zh("離島")),
        ].map { code, english, chineseName in
            DistrictMark(id: code, name: chinese ? chineseName : english, nameEn: english, latitude: 22.33, longitude: 114.16, visited: false, cellCount: 1000, exploredCells: 0)
        }
    }
}

/// The footprint sheet, in the map sheet's grey blocks: how much is explored, then the 18 districts as photo tiles.
struct FootprintBoard: View {
    var marks: [DistrictMark]
    var fraction: Double
    var chinese: Bool
    var onSelectDistrict: (DistrictMark) -> Void

    private var percent: Int { FootprintStory.percent(fraction) }
    /// Any walking at all reads as a start, never as "0%".
    private var percentText: String { percent == 0 && fraction > 0 ? "<1%" : "\(percent)%" }
    private var visitedCount: Int { marks.filter(\.visited).count }
    private var ordered: [DistrictMark] {
        marks.sorted { $0.fraction == $1.fraction ? $0.name < $1.name : $0.fraction > $1.fraction }
    }

    private let columns = [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)]

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            summary
            Text(chinese ? zh("十八區") : "Districts")
                .font(.footnote.weight(.semibold))
                .foregroundStyle(Theme.textSecondary)
                .padding(.top, 4)
                .accessibilityAddTraits(.isHeader)
            LazyVGrid(columns: columns, spacing: 10) {
                ForEach(ordered) { mark in
                    districtTile(mark)
                }
            }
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
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.fill, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .accessibilityElement(children: .combine)
        .accessibilityLabel(chinese ? zh("探索了香港 \(percent)%，18 區之中已到訪 \(visitedCount) 區") : "\(percent) percent of Hong Kong, \(visitedCount) of 18 districts")
    }

    /// A photo of the district, its name, and how much of it has been walked.
    private func districtTile(_ mark: DistrictMark) -> some View {
        let share = FootprintStory.percent(mark.fraction)
        return Button { onSelectDistrict(mark) } label: {
            VStack(alignment: .leading, spacing: 8) {
                Color.clear
                    .frame(height: 96)
                    .overlay {
                        // Only the stored photo, so a district always shows the same picture.
                        PlacePhoto(key: "district-photo-\(mark.id)", name: "\(mark.nameEn) District", latitude: mark.latitude, longitude: mark.longitude, known: mark.photo, exact: mark.photo != nil)
                    }
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                Text(mark.name)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Theme.textPrimary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)
                HStack(spacing: 8) {
                    progressBar(mark.fraction, height: 4)
                    Text(mark.visited && share == 0 ? "<1%" : "\(share)%")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(mark.visited ? Theme.brandText : Theme.textSecondary)
                        .monospacedDigit()
                }
            }
            .padding(8)
            .background(Theme.fill, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .contentShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        }
        .buttonStyle(SheetTap())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(mark.visited
            ? (chinese ? zh("\(mark.name)，已探索 \(share)%") : "\(mark.name), \(share) percent explored")
            : (chinese ? zh("\(mark.name)，尚未到訪") : "\(mark.name), not yet"))
        .accessibilityHint(chinese ? zh("在地圖上顯示這一區") : "Shows this district on the map")
        .accessibilityAddTraits(.isButton)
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
