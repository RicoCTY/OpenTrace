import SwiftUI
import UIKit
import WTDesignSystem
import WTCore

struct AppSettingsScreen: View {
    var onOpen: (AppRoute) -> Void

    @Environment(\.locale) private var locale
    @Environment(\.openURL) private var openURL
    @AppStorage(LocalProfile.handleKey) private var handle = ""
    @AppStorage(AppearanceMode.storageKey) private var appearance = AppearanceMode.system.rawValue
    @State private var query = ""

    private var chinese: Bool { locale.prefersChinese }

    private struct Entry: Identifiable {
        var id: String { title }
        var symbol: String
        var title: String
        var subtitle: String
        var value: String?
        var action: () -> Void
    }

    private var entries: [Entry] {
        let mode = AppearanceMode(rawValue: appearance) ?? .system
        return [
            Entry(symbol: "person", title: chinese ? zh("帳戶") : "Account",
                  subtitle: chinese ? zh("名稱、帳戶名稱及簡介") : "Name, handle and bio",
                  value: LocalProfile.shownHandle(handle)) { onOpen(.account) },
            Entry(symbol: "checkmark.shield", title: chinese ? zh("私隱與安全") : "Privacy and safety",
                  subtitle: chinese ? zh("足跡、位置及分享") : "Footprint, location and sharing",
                  value: nil) { onOpen(.privacy) },
            Entry(symbol: "circle.lefthalf.filled", title: chinese ? zh("外觀") : "Appearance",
                  subtitle: chinese ? zh("日間、夜間或跟隨系統") : "Day, Night or follow the system",
                  value: mode.title(chinese: chinese)) { onOpen(.appearance) },
            Entry(symbol: "globe", title: chinese ? zh("語言") : "Languages",
                  subtitle: chinese ? zh("在 iPhone 設定中更改 App 語言") : "Change the app language in iPhone Settings",
                  value: chinese ? (ChineseScript.prefersSimplified ? "简体中文" : "繁體中文") : "English") {
                if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
            },
            Entry(symbol: "externaldrive", title: chinese ? zh("儲存空間與資料") : "Storage and data",
                  subtitle: chinese ? zh("清除對話、路線及收藏") : "Clear chats, routes and saves",
                  value: nil) { onOpen(.storage) },
            Entry(symbol: "info.circle", title: chinese ? zh("關於 OpenTrace") : "About OpenTrace",
                  subtitle: chinese ? zh("版本、資料來源及說明") : "Version, data sources and help",
                  value: nil) { onOpen(.about) },
        ]
    }

    var body: some View {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        let shown = trimmed.isEmpty ? entries : entries.filter {
            $0.title.localizedCaseInsensitiveContains(trimmed) || $0.subtitle.localizedCaseInsensitiveContains(trimmed)
        }
        ScrollView {
            LazyVStack(spacing: 0) {
                XSearchBar(text: $query, placeholder: chinese ? zh("搜尋設定") : "Search settings")
                    .padding(.horizontal, 16)
                    .padding(.vertical, 8)
                ForEach(shown) { entry in
                    XSettingsRow(entry.title, symbol: entry.symbol, subtitle: trimmed.isEmpty ? nil : entry.subtitle, value: entry.value, action: entry.action)
                }
            }
        }
        .scrollDismissesKeyboard(.immediately)
        .xNavigation(chinese ? zh("設定與私隱") : "Settings and privacy")
    }
}

struct AppearanceScreen: View {
    @Environment(\.locale) private var locale
    @AppStorage(AppearanceMode.storageKey) private var appearance = AppearanceMode.system.rawValue
    @State private var picking = false

    private var chinese: Bool { locale.prefersChinese }
    private var mode: AppearanceMode { AppearanceMode(rawValue: appearance) ?? .system }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(chinese ? zh("管理顏色和背景。這些設定將套用於此裝置上的 OpenTrace。") : "Manage your colour and background. These settings affect OpenTrace on this device.")
                .font(.subheadline)
                .foregroundStyle(Theme.textSecondary)
                .padding(.horizontal, 20)
                .padding(.top, 12)
                .padding(.bottom, 8)
            Button {
                picking = true
            } label: {
                HStack {
                    Text(chinese ? zh("主題") : "Theme")
                        .font(.body.weight(.medium))
                        .foregroundStyle(Theme.textPrimary)
                    Spacer()
                    Text(mode.title(chinese: chinese))
                        .foregroundStyle(Theme.textSecondary)
                    Image(systemName: "ellipsis")
                        .rotationEffect(.degrees(90))
                        .foregroundStyle(Theme.textSecondary)
                        .frame(width: 24)
                }
                .padding(.horizontal, 20)
                .frame(minHeight: 56)
                .contentShape(Rectangle())
            }
            .buttonStyle(XPress())
            .accessibilityLabel(chinese ? zh("主題") : "Theme")
            .accessibilityValue(mode.title(chinese: chinese))
            Spacer()
        }
        .xNavigation(chinese ? zh("外觀") : "Appearance")
        .sheet(isPresented: $picking) {
            XOptionSheet(
                title: chinese ? zh("主題") : "Theme",
                options: AppearanceMode.allCases.map { .init(id: $0, symbol: $0.symbol, title: $0.title(chinese: chinese)) },
                selection: Binding(get: { mode }, set: { appearance = $0.rawValue }),
                doneTitle: chinese ? zh("完成") : "Done",
                closeLabel: chinese ? zh("關閉") : "Close",
                onDone: { picking = false }
            )
            .presentationDetents([.height(XOptionSheet<AppearanceMode>.height(for: AppearanceMode.allCases.count))])
            .presentationCornerRadius(32)
            .presentationBackground(Theme.surfaceElevated)
        }
    }
}

struct AccountInfoScreen: View {
    @Environment(\.locale) private var locale
    @AppStorage(LocalProfile.nameKey) private var name = ""
    @AppStorage(LocalProfile.handleKey) private var handle = ""
    @AppStorage(LocalProfile.bioKey) private var bio = ""

    private var chinese: Bool { locale.prefersChinese }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                field(chinese ? zh("名稱") : "Name", text: $name, placeholder: chinese ? zh("訪客") : "Guest")
                field(chinese ? zh("帳戶名稱") : "Handle", text: $handle, placeholder: "guest", prefix: "@")
                field(chinese ? zh("簡介") : "Bio", text: $bio, placeholder: chinese ? zh("你喜歡怎樣遊覽香港？") : "How do you like to explore Hong Kong?", multiline: true)
                Text(chinese ? zh("目前以訪客身份使用。在開放登入前，資料只會保存在此裝置。") : "You're using OpenTrace as a guest. This stays on this device until sign-in opens.")
                    .font(.footnote)
                    .foregroundStyle(Theme.textSecondary)
            }
            .padding(20)
        }
        .scrollDismissesKeyboard(.immediately)
        .xNavigation(chinese ? zh("帳戶") : "Account")
    }

    private func field(_ label: String, text: Binding<String>, placeholder: String, prefix: String? = nil, multiline: Bool = false) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(label)
                .font(.footnote.weight(.semibold))
                .foregroundStyle(Theme.textSecondary)
            HStack(spacing: 2) {
                if let prefix { Text(prefix).foregroundStyle(Theme.textSecondary) }
                TextField(placeholder, text: text, axis: multiline ? .vertical : .horizontal)
                    .lineLimit(multiline ? 2...4 : 1...1)
                    .textInputAutocapitalization(prefix == nil ? .sentences : .never)
                    .autocorrectionDisabled(prefix != nil)
            }
            .font(.body)
            .padding(.horizontal, 14)
            .padding(.vertical, 12)
            .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).stroke(Theme.stroke, lineWidth: 1))
        }
    }
}

struct PrivacyScreen: View {
    @Environment(\.locale) private var locale
    @Environment(\.openURL) private var openURL
    @AppStorage(LocalProfile.showFootprintKey) private var showFootprint = true

    private var chinese: Bool { locale.prefersChinese }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                toggleRow(
                    title: chinese ? zh("在個人檔案顯示足跡") : "Show footprint on profile",
                    detail: chinese ? zh("其他人可以看到你探索了香港多少地方。") : "Others see how much of Hong Kong you've explored.",
                    isOn: $showFootprint
                )
                Hairline().padding(.leading, 20)
                XSettingsRow(
                    chinese ? zh("位置權限") : "Location access",
                    symbol: "location",
                    subtitle: chinese ? zh("用於尋找附近的廁所、空調及座位") : "Used to find toilets, air-con and seats near you"
                ) {
                    if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
                }
                Text(chinese ? zh("AI 規劃路線時只會收到你附近地點的名稱，不會取得你的準確位置。") : "The AI planner only gets the name of a place near you, never your exact location.")
                    .font(.footnote)
                    .foregroundStyle(Theme.textSecondary)
                    .padding(.horizontal, 20)
                    .padding(.top, 8)
            }
        }
        .xNavigation(chinese ? zh("私隱與安全") : "Privacy and safety")
    }

    private func toggleRow(title: String, detail: String, isOn: Binding<Bool>) -> some View {
        Toggle(isOn: isOn) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.body.weight(.medium)).foregroundStyle(Theme.textPrimary)
                Text(detail).font(.subheadline).foregroundStyle(Theme.textSecondary)
            }
        }
        .tint(Theme.brand)
        .padding(.horizontal, 20)
        .padding(.vertical, 12)
    }
}

struct StorageScreen: View {
    var chatCount: Int
    var routeCount: Int
    var linkCount: Int
    var onClearChats: () -> Void
    var onClearRoutes: () -> Void
    var onClearLinks: () -> Void

    @Environment(\.locale) private var locale
    @State private var confirm: Target?

    private var chinese: Bool { locale.prefersChinese }

    private enum Target: Identifiable {
        case chats, routes, links
        var id: Self { self }
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 0) {
                XSettingsRow(chinese ? zh("清除對話紀錄") : "Clear chat history", symbol: "bubble.left.and.bubble.right",
                             value: "\(chatCount)", showsChevron: false, tint: Theme.danger) { confirm = .chats }
                XSettingsRow(chinese ? zh("清除已儲存路線") : "Clear saved routes", symbol: "point.topleft.down.to.point.bottomright.curvepath",
                             value: "\(routeCount)", showsChevron: false, tint: Theme.danger) { confirm = .routes }
                XSettingsRow(chinese ? zh("清除收藏地點") : "Clear saved places", symbol: "bookmark",
                             value: "\(linkCount)", showsChevron: false, tint: Theme.danger) { confirm = .links }
                Text(chinese ? zh("這些資料只儲存在此裝置。") : "All of this is stored on this device only.")
                    .font(.footnote)
                    .foregroundStyle(Theme.textSecondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 20)
                    .padding(.top, 8)
            }
        }
        .xNavigation(chinese ? zh("儲存空間與資料") : "Storage and data")
        .confirmationDialog(
            chinese ? zh("刪除後無法復原。") : "This can't be undone.",
            isPresented: Binding(get: { confirm != nil }, set: { if !$0 { confirm = nil } }),
            titleVisibility: .visible,
            presenting: confirm
        ) { target in
            Button(chinese ? zh("清除") : "Clear", role: .destructive) {
                UINotificationFeedbackGenerator().notificationOccurred(.warning)
                switch target {
                case .chats: onClearChats()
                case .routes: onClearRoutes()
                case .links: onClearLinks()
                }
            }
            Button(chinese ? zh("取消") : "Cancel", role: .cancel) {}
        }
    }
}

struct AboutScreen: View {
    @Environment(\.locale) private var locale
    private var chinese: Bool { locale.prefersChinese }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 14) {
                    AppLogoMark(size: 56)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("OpenTrace").font(.title3.weight(.heavy)).foregroundStyle(Theme.textPrimary)
                        Text(version).font(.subheadline).foregroundStyle(Theme.textSecondary)
                    }
                }
                .padding(20)
                Hairline()
                info(chinese ? zh("AI 路線") : "AI routes", chinese ? zh("使用 DeepSeek 從精選香港地點中挑選站點。") : "Planned with DeepSeek from a curated list of Hong Kong places.")
                info(chinese ? zh("天氣及警告") : "Weather and warnings", chinese ? zh("香港天文台開放數據。") : "Hong Kong Observatory open data.")
                info(chinese ? zh("地圖及附近設施") : "Maps and amenities", chinese ? zh("Apple 地圖；廁所、商場及公園資料來自 Apple 地圖搜尋。") : "Apple Maps. Toilets, malls and parks come from Apple Maps search.")
                sources
                info(chinese ? zh("主頁路線") : "Home routes", chinese ? zh("目前為示範路線，正式分享將於開放登入後推出。") : "Sample routes for now. Live sharing arrives with sign-in.")
            }
        }
        .xNavigation(chinese ? zh("關於 OpenTrace") : "About OpenTrace")
    }

    private var version: String {
        let info = Bundle.main.infoDictionary
        let short = info?["CFBundleShortVersionString"] as? String ?? "1.0"
        let build = info?["CFBundleVersion"] as? String ?? "1"
        return chinese ? zh("版本 \(short)（\(build)）") : "Version \(short) (\(build))"
    }

    private var sources: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 6) {
                Text(chinese ? zh("今日好去處") : "What's on")
                    .font(.body.weight(.bold))
                    .foregroundStyle(Theme.textPrimary)
                Text(chinese ? zh("活動每日由以下香港政府開放數據更新：") : "Events are refreshed daily from Hong Kong government open data:")
                    .font(.subheadline)
                    .foregroundStyle(Theme.textSecondary)
                ForEach(CityEvents.sources, id: \.url) { item in
                    if let url = URL(string: item.url) {
                        Link(chinese ? item.zh : item.en, destination: url)
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(Theme.brandText)
                    }
                }
                Text(chinese ? zh("沒有座標的場地以 Apple 地圖搜尋定位。") : "Venues without coordinates are located with Apple Maps search.")
                    .font(.footnote)
                    .foregroundStyle(Theme.textSecondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 20)
            .padding(.vertical, 14)
            .overlay(alignment: .bottom) { Hairline() }
            source(
                chinese ? zh("地點相片") : "Place photos",
                chinese
                    ? zh("相片來自維基共享資源（Wikimedia Commons），只採用 CC BY、CC BY-SA、CC0 或公有領域等自由授權的相片，並在相片上註明作者及授權。如附近沒有合適相片，則使用 Apple 地圖「四處看看」的街景。")
                    : "Photos come from Wikimedia Commons. Only freely licensed photos (CC BY, CC BY-SA, CC0 or public domain) are used, and each shows its author and licence. Where there is none nearby, the street view comes from Apple Maps Look Around.",
                link: (chinese ? zh("關於維基共享資源授權") : "About Wikimedia Commons licences", "https://commons.wikimedia.org/wiki/Commons:Reusing_content_outside_Wikimedia")
            )
        }
    }

    private func source(_ title: String, _ detail: String, link: (String, String)) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.body.weight(.bold)).foregroundStyle(Theme.textPrimary)
            Text(detail).font(.subheadline).foregroundStyle(Theme.textSecondary).fixedSize(horizontal: false, vertical: true)
            if let url = URL(string: link.1) {
                Link(link.0, destination: url)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Theme.brandText)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 20)
        .padding(.vertical, 14)
        .overlay(alignment: .bottom) { Hairline() }
    }

    private func info(_ title: String, _ detail: String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title).font(.body.weight(.bold)).foregroundStyle(Theme.textPrimary)
            Text(detail).font(.subheadline).foregroundStyle(Theme.textSecondary).fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 20)
        .padding(.vertical, 14)
        .overlay(alignment: .bottom) { Hairline() }
    }
}
