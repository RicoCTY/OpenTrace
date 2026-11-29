import PhotosUI
import SwiftUI
import UIKit
import WTDesignSystem
import WTCore
import WTMap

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
            Entry(symbol: "photo.on.rectangle", title: chinese ? zh("相片來源") : "Photo credits",
                  subtitle: chinese ? zh("地點相片的作者及授權") : "Who took each place photo, and its licence",
                  value: nil) { onOpen(.photoCredits) },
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
        .shrinksTabBar()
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
    @Environment(ContentStore.self) private var content
    @Environment(SessionStore.self) private var session
    @AppStorage(LocalProfile.nameKey) private var storedName = ""
    @AppStorage(LocalProfile.handleKey) private var storedHandle = ""
    @AppStorage(LocalProfile.bioKey) private var storedBio = ""
    @AppStorage(LocalProfile.avatarRevisionKey) private var avatarRevision = 0
    @State private var name = ""
    @State private var handle = ""
    @State private var bio = ""
    @State private var tint = ""
    @State private var photoItem: PhotosPickerItem?
    @State private var picked: UIImage?
    @State private var localPhoto: UIImage?
    @State private var loaded = false
    @State private var saving = false
    @State private var message: String?
    @State private var savedNotice = false
    @State private var confirmSignOut = false

    private var chinese: Bool { locale.prefersChinese }
    private var baselineName: String { content.profile?.displayName ?? storedName }
    private var baselineHandle: String { content.profile?.handle ?? storedHandle }
    private var baselineBio: String { content.profile?.bio ?? storedBio }
    private var baselineTint: String { content.profile?.avatarTint ?? "" }
    private var changed: Bool {
        picked != nil
            || name.trimmingCharacters(in: .whitespacesAndNewlines) != baselineName.trimmingCharacters(in: .whitespacesAndNewlines)
            || handle.trimmingCharacters(in: .whitespaces).lowercased() != baselineHandle.trimmingCharacters(in: .whitespaces).lowercased()
            || bio.trimmingCharacters(in: .whitespacesAndNewlines) != baselineBio.trimmingCharacters(in: .whitespacesAndNewlines)
            || tint != baselineTint
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                avatarPicker
                if let email = session.email {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(chinese ? zh("電郵") : "Email")
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(Theme.textSecondary)
                        Text(email)
                            .font(.body)
                            .foregroundStyle(Theme.textPrimary)
                    }
                }
                field(chinese ? zh("名稱") : "Name", text: $name, placeholder: chinese ? zh("其他人會看到的名稱") : "What people see")
                field(chinese ? zh("帳戶名稱") : "Handle", text: $handle, placeholder: "yourname", prefix: "@")
                Text(chinese ? zh("3 至 20 個小楷英文字母、數字或底線。") : "3 to 20 lowercase letters, numbers or underscores.")
                    .font(.footnote)
                    .foregroundStyle(Theme.textSecondary)
                    .padding(.top, -10)
                field(chinese ? zh("簡介") : "Bio", text: $bio, placeholder: chinese ? zh("你喜歡怎樣遊覽香港？") : "How do you like to explore Hong Kong?", multiline: true, limit: 280)
                if let message {
                    Text(message)
                        .font(.subheadline)
                        .foregroundStyle(Theme.danger)
                }
                if savedNotice {
                    Label(chinese ? zh("已儲存個人檔案") : "Profile saved", systemImage: "checkmark.circle.fill")
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(Theme.success)
                }
                InkButton(chinese ? zh("儲存") : "Save", isLoading: saving, action: save)
                    .disabled(!changed || saving)
                    .opacity(changed ? 1 : 0.4)
                Hairline().padding(.vertical, 6)
                Button(role: .destructive) {
                    confirmSignOut = true
                } label: {
                    Label(chinese ? zh("登出") : "Sign out", systemImage: "rectangle.portrait.and.arrow.right")
                        .font(.body.weight(.semibold))
                        .foregroundStyle(Theme.danger)
                        .frame(maxWidth: .infinity, minHeight: 48, alignment: .leading)
                }
            }
            .padding(20)
        }
        .scrollDismissesKeyboard(.immediately)
        .shrinksTabBar()
        .xNavigation(chinese ? zh("帳戶") : "Account")
        .onAppear {
            localPhoto = LocalAvatar.image()
            load()
        }
        .task {
            if content.profile == nil {
                await content.refreshProfile()
                if !changed { load(force: true) }
            }
        }
        .onChange(of: content.profile) { _, _ in if !changed { load(force: true) } }
        .onChange(of: avatarRevision) { _, _ in localPhoto = LocalAvatar.image() }
        .onChange(of: changed) { _, isDirty in if isDirty { savedNotice = false } }
        .confirmationDialog(chinese ? zh("要登出嗎？") : "Sign out of OpenTrace?", isPresented: $confirmSignOut, titleVisibility: .visible) {
            Button(chinese ? zh("登出") : "Sign out", role: .destructive) {
                Task { await session.signOut() }
            }
        } message: {
            Text(chinese ? zh("你的路線和收藏已儲存在帳戶中，再次登入即可取回。") : "Your routes and saves stay in your account. Sign in again to get them back.")
        }
    }

    private func load() { load(force: false) }

    private func load(force: Bool) {
        guard force || !loaded else { return }
        if let profile = content.profile {
            name = profile.displayName ?? ""
            handle = profile.handle ?? ""
            bio = profile.bio ?? ""
            tint = profile.avatarTint ?? ""
        } else {
            name = storedName
            handle = storedHandle
            bio = storedBio
            tint = ""
        }
        loaded = true
    }

    private var avatarPicker: some View {
        let shownPhoto = picked ?? localPhoto
        let remoteURL = shownPhoto == nil ? content.profile?.photoURL : nil
        return VStack(spacing: 8) {
            PhotosPicker(selection: $photoItem, matching: .images) {
                XAvatar(
                    size: 96,
                    photo: shownPhoto,
                    photoURL: remoteURL
                )
                .overlay(alignment: .bottomTrailing) {
                    Image(systemName: "camera.circle.fill")
                        .font(.system(size: 28))
                        .symbolRenderingMode(.palette)
                        .foregroundStyle(Theme.surface, Theme.textPrimary)
                }
            }
            .buttonStyle(.plain)
            .frame(maxWidth: .infinity)
            .accessibilityLabel(chinese ? zh("上傳頭像") : "Upload icon")
            .onChange(of: photoItem) { _, item in
                guard let item else { return }
                Task {
                    if let data = try? await item.loadTransferable(type: Data.self),
                       let image = UIImage(data: data) {
                        picked = image
                        savedNotice = false
                        message = nil
                    } else {
                        message = chinese ? zh("未能讀取所選相片，請選擇另一張。") : "Couldn't read that photo. Please try another one."
                    }
                }
            }
            Text(chinese ? zh("點按頭像以上傳相片") : "Tap the icon to upload a photo")
                .font(.footnote)
                .foregroundStyle(Theme.textSecondary)
        }
    }

    private func save() {
        let cleanHandle = handle.trimmingCharacters(in: .whitespaces).lowercased()
        if !cleanHandle.isEmpty, cleanHandle.range(of: "^[a-z0-9_]{3,20}$", options: .regularExpression) == nil {
            message = chinese ? zh("帳戶名稱只可使用 3 至 20 個小楷英文字母、數字或底線。") : "Handles use 3 to 20 lowercase letters, numbers or underscores."
            return
        }
        saving = true
        message = nil
        savedNotice = false
        let chosenImage = picked
        Task {
            defer { saving = false }
            do {
                var uploaded: String?
                var uploadedJPEG: Data?
                if let chosenImage, let jpeg = LocalAvatar.jpeg(chosenImage) {
                    uploaded = try await content.uploadAvatar(jpeg)
                    uploadedJPEG = jpeg
                }
                try await content.updateProfile(name: name, handle: cleanHandle, bio: bio, tint: tint, avatarURL: uploaded)
                if let uploadedJPEG {
                    try? LocalAvatar.save(uploadedJPEG)
                    localPhoto = UIImage(data: uploadedJPEG)
                }
                picked = nil
                photoItem = nil
                load(force: true)
                savedNotice = true
                UINotificationFeedbackGenerator().notificationOccurred(.success)
            } catch {
                Log.error("profile save failed: \(error)")
                let text = String(describing: error)
                message = text.contains("duplicate") || text.contains("23505")
                    ? (chinese ? zh("此帳戶名稱已被使用。") : "That handle is taken.")
                    : (chinese ? zh("未能儲存，請再試一次。") : "Couldn't save. Try again.")
            }
        }
    }

    private func field(_ label: String, text: Binding<String>, placeholder: String, prefix: String? = nil, multiline: Bool = false, limit: Int? = nil) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(label)
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(Theme.textSecondary)
                Spacer()
                if let limit {
                    Text("\(text.wrappedValue.count)/\(limit)")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(text.wrappedValue.count > limit ? Theme.danger : Theme.textSecondary)
                }
            }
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
        .shrinksTabBar()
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
        .shrinksTabBar()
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
                info(chinese ? zh("主頁路線") : "Home routes", chinese ? zh("由導賞員及用戶分享，經審核後顯示。") : "Shared by guides and members, shown once reviewed.")
            }
        }
        .shrinksTabBar()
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
                chinese ? zh("附近餐廳") : "Nearby restaurants",
                chinese
                    ? zh("地圖上的餐廳來自食物環境衞生署「食肆牌照」開放數據，經空間數據共享平台提供，並儲存在 OpenTrace 資料庫。")
                    : "Restaurants on the map are the Food and Environmental Hygiene Department's licensed restaurants, from the Common Spatial Data Infrastructure, stored in OpenTrace's database.",
                link: (chinese ? zh("查看資料集") : "View the dataset", "https://data.gov.hk/en-data/dataset/hk-fehd-fehdlmis-restaurant-licences")
            )
            source(
                chinese ? zh("地點相片") : "Place photos",
                chinese
                    ? zh("相片來自維基共享資源（Wikimedia Commons），只採用 CC BY、CC BY-SA、CC0 或公有領域等自由授權的相片。每張相片的作者及授權列於「設定」>「相片來源」。如沒有合適相片，則使用 Apple 地圖「四處看看」的街景。")
                    : "Photos come from Wikimedia Commons. Only freely licensed photos (CC BY, CC BY-SA, CC0 or public domain) are used; every photo's author and licence is listed in Settings > Photo credits. Where there is none, the street view comes from Apple Maps Look Around.",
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

/// Author and licence for every photo the app shows, as Creative Commons licences require.
struct PhotoCreditsScreen: View {
    @Environment(\.locale) private var locale
    @Environment(ContentStore.self) private var content
    @Environment(\.openURL) private var openURL

    private var chinese: Bool { locale.prefersChinese }

    private var credits: [PhotoCredit] {
        let places = content.places.compactMap { place in
            place.photo.map { PhotoCredit(place: chinese ? zh(place.nameZh).isEmpty ? place.nameEn : zh(place.nameZh) : place.nameEn, photo: $0) }
        }
        let known = Set(places.map(\.id))
        return places + PlacePhoto.venueCredits().filter { !known.contains($0.id) }
    }

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 0) {
                Text(chinese
                     ? zh("OpenTrace 的地點相片來自維基共享資源，以 Creative Commons 或公有領域授權使用。點按可查看原圖及完整授權。")
                     : "OpenTrace's place photos come from Wikimedia Commons under Creative Commons or public domain licences. Tap one to see the original and its full licence.")
                    .font(.subheadline)
                    .foregroundStyle(Theme.textSecondary)
                    .padding(.horizontal, 20)
                    .padding(.vertical, 12)
                ForEach(credits) { credit in
                    Button {
                        if let page = credit.photo.page { openURL(page) }
                    } label: {
                        HStack(spacing: 12) {
                            AsyncImage(url: credit.photo.small) { image in
                                image.resizable().scaledToFill()
                            } placeholder: {
                                Skeleton(cornerRadius: 0)
                            }
                            .frame(width: 52, height: 52)
                            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                            VStack(alignment: .leading, spacing: 2) {
                                Text(credit.place)
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(Theme.textPrimary)
                                    .lineLimit(1)
                                Text(credit.photo.author)
                                    .font(.footnote)
                                    .foregroundStyle(Theme.textSecondary)
                                    .lineLimit(1)
                                Text(credit.photo.license)
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(Theme.brandText)
                            }
                            Spacer(minLength: 8)
                            if credit.photo.page != nil {
                                Image(systemName: "arrow.up.right")
                                    .font(.footnote.weight(.semibold))
                                    .foregroundStyle(Theme.textSecondary)
                            }
                        }
                        .padding(.horizontal, 20)
                        .padding(.vertical, 10)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(XPress())
                    .disabled(credit.photo.page == nil)
                    .accessibilityElement(children: .combine)
                }
            }
            .padding(.bottom, 24)
        }
        .shrinksTabBar()
        .xNavigation(chinese ? zh("相片來源") : "Photo credits")
    }
}
