import SwiftUI
import UIKit
import WTCore

/// Neutral black, white and grey for the interface; sky blue is kept for routes, links and the AI mark.
public enum Theme {
    public static let brand = dynamic(light: 0x1D9BF0, dark: 0x1D9BF0)
    /// Passes 4.5:1 on white for small text; the plain brand blue is reserved for fills and icons.
    public static let brandText = dynamic(light: 0x0B78C2, dark: 0x4CB2F5)
    public static let brandSubtle = dynamic(light: 0xE8F5FD, dark: 0x0B2A3D)
    /// Page canvas. Cards and sheets sit on it in `surface`.
    public static let background = dynamic(light: 0xF6F6F6, dark: 0x000000)
    public static let surface = dynamic(light: 0xFFFFFF, dark: 0x121212)
    public static let surfaceElevated = dynamic(light: 0xFFFFFF, dark: 0x1C1C1E)
    /// Grey wells: search bars, the AI composer, suggestion cards, time boxes.
    public static let fill = dynamic(light: 0xEEEEEE, dark: 0x262628)
    public static let textPrimary = dynamic(light: 0x000000, dark: 0xF2F2F2)
    public static let textSecondary = dynamic(light: 0x5E5E5E, dark: 0x9A9A9E)
    public static let separator = dynamic(light: 0xE8E8E8, dark: 0x2C2C2E)
    /// Outlined buttons and chips.
    public static let stroke = dynamic(light: 0xD6D6D6, dark: 0x3A3A3C)
    /// Primary call to action: black on Day, white on Night.
    public static let ink = dynamic(light: 0x000000, dark: 0xFFFFFF)
    public static let onInk = dynamic(light: 0xFFFFFF, dark: 0x000000)
    public static let cardShadow = Color.black.opacity(0.08)
    public static let success = dynamic(light: 0x00875A, dark: 0x00BA7C)
    public static let warningText = Color(hex: 0xB26A00)
    public static let warningFill = Color(hex: 0xFFB020)
    public static let danger = dynamic(light: 0xE0245E, dark: 0xF4212E)
    public static let onBrand = Color.white
    public static let fog = Color(white: 0.45).opacity(0.45)
    public static let scrim = Color.black.opacity(0.4)

    /// The app logo's sky-to-deep blue, used for banners and the route sketch backdrop.
    public static var brandGradient: LinearGradient {
        LinearGradient(
            colors: [Color(hex: 0x2EC5FF), Color(hex: 0x1D9BF0), Color(hex: 0x1A5CFF)],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )
    }

    public static let progressScale: [Color] = [
        Color(hex: 0xE8F5FD),
        Color(hex: 0xA5D8FA),
        Color(hex: 0x5DBBF5),
        Color(hex: 0x1D9BF0),
        Color(hex: 0x1A5CFF),
    ]

    public static func progressColor(for fraction: Double) -> Color {
        let index = min(progressScale.count - 1, max(0, Int((fraction * Double(progressScale.count)).rounded(.down))))
        return progressScale[fraction >= 1 ? progressScale.count - 1 : index]
    }

    public static let cornerTile: CGFloat = 16
    public static let cornerButton: CGFloat = 12
    public static let buttonHeight: CGFloat = 52
    /// Sheet and panel titles.
    public static let sheetTitle = Font.system(size: 22, weight: .semibold)
    public static let avatar: CGFloat = 80
    public static let hairline: CGFloat = 0.5

    private static func dynamic(light: UInt32, dark: UInt32) -> Color {
        Color(uiColor: UIColor { traits in
            UIColor(hex: traits.userInterfaceStyle == .dark ? dark : light)
        })
    }

    public static func uiColor(light: UInt32, dark: UInt32) -> UIColor {
        UIColor { traits in
            UIColor(hex: traits.userInterfaceStyle == .dark ? dark : light)
        }
    }
}

public enum AppearanceMode: String, CaseIterable, Identifiable, Sendable {
    case system, day, night

    public static let storageKey = "opentrace.appearance"

    public var id: String { rawValue }

    public var symbol: String {
        switch self {
        case .system: "circle.lefthalf.filled"
        case .day: "sun.max"
        case .night: "moon"
        }
    }

    public func title(chinese: Bool) -> String {
        switch self {
        case .system: chinese ? zh("跟隨系統") : "System"
        case .day: chinese ? zh("日間") : "Day"
        case .night: chinese ? zh("夜間") : "Night"
        }
    }

    public var interfaceStyle: UIUserInterfaceStyle {
        switch self {
        case .system: .unspecified
        case .day: .light
        case .night: .dark
        }
    }

    /// Sets the style on every window so sheets and full-screen covers follow straight away.
    /// `preferredColorScheme(nil)` alone does not always fall back to the system setting.
    @MainActor
    public func apply() {
        for scene in UIApplication.shared.connectedScenes {
            guard let windowScene = scene as? UIWindowScene else { continue }
            for window in windowScene.windows {
                window.overrideUserInterfaceStyle = interfaceStyle
            }
        }
    }
}

public extension Color {
    init(hex: UInt32) {
        let red = Double((hex >> 16) & 0xFF) / 255
        let green = Double((hex >> 8) & 0xFF) / 255
        let blue = Double(hex & 0xFF) / 255
        self.init(red: red, green: green, blue: blue)
    }
}

extension UIColor {
    convenience init(hex: UInt32) {
        self.init(
            red: CGFloat((hex >> 16) & 0xFF) / 255,
            green: CGFloat((hex >> 8) & 0xFF) / 255,
            blue: CGFloat(hex & 0xFF) / 255,
            alpha: 1
        )
    }
}

public enum Motion {
    public static let spring = Animation.spring(duration: 0.42, bounce: 0.16)
}

public extension View {
    func softShadow() -> some View {
        shadow(color: Theme.cardShadow, radius: 16, y: 8)
    }
}
