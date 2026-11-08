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
                name: chinese ? area.nameZh : area.nameEn,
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
            return chinese ? "香港還沒有你的足跡" : "Hong Kong is still a blank page"
        case 1..<10:
            return chinese ? "剛剛踏出第一步" : "First steps on the map"
        case 10..<30:
            return chinese ? "開始熟悉這座城市" : "The city is getting familiar"
        case 30..<60:
            return chinese ? "半個香港還在等你" : "Half of Hong Kong is still waiting"
        case 60..<90:
            return chinese ? "你已經很熟悉香港" : "Local mode"
        default:
            return chinese ? "幾乎走遍香港" : "Almost everywhere"
        }
    }

    private static func fallback(chinese: Bool) -> [DistrictMark] {
        [
            ("CW", "Central and Western", "中西區"), ("WC", "Wan Chai", "灣仔"), ("E", "Eastern", "東區"),
            ("S", "Southern", "南區"), ("YTM", "Yau Tsim Mong", "油尖旺"), ("SSP", "Sham Shui Po", "深水埗"),
            ("KC", "Kowloon City", "九龍城"), ("WTS", "Wong Tai Sin", "黃大仙"), ("KT", "Kwun Tong", "觀塘"),
            ("KTS", "Kwai Tsing", "葵青"), ("TW", "Tsuen Wan", "荃灣"), ("TM", "Tuen Mun", "屯門"),
            ("YL", "Yuen Long", "元朗"), ("N", "North", "北區"), ("TP", "Tai Po", "大埔"),
            ("ST", "Sha Tin", "沙田"), ("SK", "Sai Kung", "西貢"), ("IS", "Islands", "離島"),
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

    private var percent: Int { FootprintStory.percent(fraction) }
    private var visitedCount: Int { marks.filter(\.visited).count }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("\(percent)%")
                        .font(.system(size: 56, weight: .bold, design: .rounded))
                        .foregroundStyle(Theme.textPrimary)
                        .monospacedDigit()
                        .accessibilityLabel(chinese ? "探索了香港 \(percent)%" : "\(percent) percent of Hong Kong")
                    Text(FootprintStory.line(percent: percent, chinese: chinese))
                        .font(.title3.weight(.semibold))
                        .foregroundStyle(Theme.textPrimary)
                        .fixedSize(horizontal: false, vertical: true)
                    Text(chinese ? "18 區之中，已到訪 \(visitedCount) 區" : "\(visitedCount) of 18 districts")
                        .font(.subheadline)
                        .foregroundStyle(Theme.textSecondary)
                }

                districtGrid

                Button(action: onShare) {
                    Label(chinese ? "分享足跡" : "Share footprint", systemImage: "square.and.arrow.up")
                        .font(.headline)
                        .frame(maxWidth: .infinity)
                        .frame(height: 52)
                        .foregroundStyle(Theme.onBrand)
                        .background(Theme.brand, in: Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityHint(chinese ? "分享一張探索香港的圖片" : "Shares a picture of how much of Hong Kong you have explored")
            }
            .padding(.bottom, 8)
        }
        .scrollBounceBehavior(.basedOnSize)
    }

    private var districtGrid: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(chinese ? "尚未到訪" : "Still to visit")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(Theme.textSecondary)
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 92), spacing: 8)], spacing: 8) {
                ForEach(marks.filter { !$0.visited }) { mark in
                    districtTile(mark)
                }
            }
            if visitedCount > 0 {
                Text(chinese ? "已到訪" : "Been")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Theme.textSecondary)
                    .padding(.top, 4)
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 92), spacing: 8)], spacing: 8) {
                    ForEach(marks.filter(\.visited)) { mark in
                        districtTile(mark)
                    }
                }
            }
        }
    }

    private func districtTile(_ mark: DistrictMark) -> some View {
        Text(mark.name)
            .font(.caption.weight(.semibold))
            .lineLimit(1)
            .minimumScaleFactor(0.7)
            .frame(maxWidth: .infinity)
            .frame(height: 34)
            .foregroundStyle(mark.visited ? Theme.onBrand : Theme.textSecondary)
            .background(mark.visited ? Theme.brand : Theme.background, in: Capsule())
            .accessibilityLabel(mark.visited
                ? (chinese ? "\(mark.name)，已到訪" : "\(mark.name), visited")
                : (chinese ? "\(mark.name)，尚未到訪" : "\(mark.name), not yet"))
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
                .font(.subheadline.weight(.bold))
                .foregroundStyle(Color(hex: 0x2F6FED))
            Text("\(percent)%")
                .font(.system(size: 84, weight: .bold, design: .rounded))
                .foregroundStyle(Color(hex: 0x1A2332))
                .monospacedDigit()
            Text(FootprintStory.line(percent: percent, chinese: chinese))
                .font(.title2.weight(.semibold))
                .foregroundStyle(Color(hex: 0x1A2332))
                .fixedSize(horizontal: false, vertical: true)
            Text(chinese ? "我探索了香港" : "I've explored Hong Kong")
                .font(.body)
                .foregroundStyle(Color(hex: 0x7C8796))

            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 3), spacing: 8) {
                ForEach(marks) { mark in
                    Text(mark.name)
                        .font(.caption.weight(.semibold))
                        .lineLimit(1)
                        .minimumScaleFactor(0.6)
                        .frame(maxWidth: .infinity)
                        .frame(height: 36)
                        .foregroundStyle(mark.visited ? Color.white : Color(hex: 0x7C8796))
                        .background(mark.visited ? Color(hex: 0x2F6FED) : Color.white, in: Capsule())
                }
            }

            Spacer(minLength: 0)
            Text(dateLine)
                .font(.caption.weight(.semibold))
                .foregroundStyle(Color(hex: 0x7C8796))
        }
        .padding(28)
        .frame(width: 360, height: 640, alignment: .topLeading)
        .background(Color(hex: 0xF4F8FC))
        .environment(\.colorScheme, .light)
    }

    private var dateLine: String {
        let formatted = Self.dateFormatter.string(from: Date())
        return chinese ? "\(formatted) · 香港" : "\(formatted) · Hong Kong"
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
