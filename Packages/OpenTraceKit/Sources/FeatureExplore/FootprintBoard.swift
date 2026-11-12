import SwiftUI
import UIKit
import WTCore
import WTDesignSystem
import WTPersistence

struct DistrictMark: Identifiable, Equatable {
    var id: String
    var name: String
    var visited: Bool
    var cellCount: Int
    var exploredCells: Int
}

public enum FootprintSummary {
    /// Share of Hong Kong walked so far, read from the local database. Touches disk, so call it off the main actor.
    public static func exploredFraction() -> Double {
        FootprintStory.fraction(of: FootprintStory.load(chinese: false).marks)
    }
}

enum FootprintStory {
    static func load(chinese: Bool) -> (marks: [DistrictMark], cells: Set<String>) {
        guard let database = try? AppDatabase.live() else {
            return (fallback(chinese: chinese), [])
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
        return (marks, cells)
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

struct FootprintBoard: View {
    var marks: [DistrictMark]
    var fraction: Double
    var chinese: Bool
    var onShare: () -> Void
    var canScroll = true
    var onAtTop: (Bool) -> Void = { _ in }

    private var percent: Int { FootprintStory.percent(fraction) }
    private var visitedCount: Int { marks.filter(\.visited).count }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                Text(FootprintStory.line(percent: percent, chinese: chinese))
                    .font(.title3.weight(.heavy))
                    .foregroundStyle(Theme.textPrimary)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityAddTraits(.isHeader)
                HStack(spacing: 16) {
                    labeledStat("\(percent)%", chinese ? zh("已探索") : "explored")
                    labeledStat("\(visitedCount)/18", chinese ? zh("地區") : "districts")
                }
                .padding(.top, 8)
                .accessibilityElement(children: .combine)
                .accessibilityLabel(chinese ? zh("探索了香港 \(percent)%，18 區之中已到訪 \(visitedCount) 區") : "\(percent) percent of Hong Kong, \(visitedCount) of 18 districts")

                Hairline().padding(.vertical, 14)

                if visitedCount > 0 {
                    section(chinese ? zh("已到訪") : "Been", marks: marks.filter(\.visited))
                }
                section(chinese ? zh("尚未到訪") : "Still to visit", marks: marks.filter { !$0.visited })

                InkButton(chinese ? zh("分享足跡") : "Share footprint", symbol: "square.and.arrow.up", size: .compact, action: onShare)
                    .padding(.top, 16)
                    .accessibilityHint(chinese ? zh("分享一張探索香港的圖片") : "Shares a picture of how much of Hong Kong you have explored")
            }
            .padding(.bottom, 8)
        }
        .scrollDisabled(!canScroll)
        .scrollBounceBehavior(.basedOnSize)
        .onScrollGeometryChange(for: Bool.self) { geo in
            geo.contentOffset.y + geo.contentInsets.top <= 1
        } action: { _, atTop in
            onAtTop(atTop)
        }
    }

    private func labeledStat(_ value: String, _ label: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 4) {
            Text(value)
                .font(.title2.weight(.heavy))
                .foregroundStyle(Theme.textPrimary)
                .monospacedDigit()
            Text(label)
                .font(.subheadline)
                .foregroundStyle(Theme.textSecondary)
        }
    }

    private func section(_ title: String, marks: [DistrictMark]) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(title)
                .font(.subheadline.weight(.bold))
                .foregroundStyle(Theme.textSecondary)
                .padding(.bottom, 4)
            ForEach(marks) { mark in
                districtRow(mark)
            }
        }
        .padding(.bottom, 8)
    }

    private func districtRow(_ mark: DistrictMark) -> some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                Image(systemName: mark.visited ? "checkmark" : "circle")
                    .font(.body.weight(.semibold))
                    .foregroundStyle(mark.visited ? Theme.textPrimary : Theme.textSecondary)
                    .frame(width: 24)
                Text(mark.name)
                    .font(.body.weight(.semibold))
                    .foregroundStyle(Theme.textPrimary)
                    .lineLimit(1)
                Spacer(minLength: 0)
            }
            .frame(minHeight: 48)
            Hairline()
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(mark.visited
            ? (chinese ? zh("\(mark.name)，已到訪") : "\(mark.name), visited")
            : (chinese ? zh("\(mark.name)，尚未到訪") : "\(mark.name), not yet"))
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
