import SwiftUI
import UIKit

public enum Theme {
    public static let brand = dynamic(light: 0x2F6FED, dark: 0x5B8CFF)
    public static let brandText = dynamic(light: 0x2F6FED, dark: 0x8FB4FF)
    public static let brandSubtle = dynamic(light: 0xE7F1FF, dark: 0x1A2A44)
    public static let background = dynamic(light: 0xF4F8FC, dark: 0x0E141B)
    public static let surface = dynamic(light: 0xFFFFFF, dark: 0x1A2230)
    public static let surfaceElevated = dynamic(light: 0xFFFFFF, dark: 0x243044)
    public static let textPrimary = dynamic(light: 0x1A2332, dark: 0xF4F7FB)
    public static let textSecondary = dynamic(light: 0x7C8796, dark: 0xA8B3C2)
    public static let separator = dynamic(light: 0xE3EAF2, dark: 0x2C3848)
    public static let cardShadow = Color(hex: 0x1B3A6B).opacity(0.07)
    public static let success = Color(hex: 0x0E8345)
    public static let warningText = Color(hex: 0xB26A00)
    public static let warningFill = Color(hex: 0xFFB020)
    public static let danger = Color(hex: 0xD92D20)
    public static let onBrand = Color.white
    public static let fog = Color(white: 0.45).opacity(0.45)

    public static let progressScale: [Color] = [
        Color(hex: 0xE7F1FF),
        Color(hex: 0xB9D4FF),
        Color(hex: 0x7AABFF),
        Color(hex: 0x2F6FED),
        Color(hex: 0x1E4FBE),
    ]

    public static func progressColor(for fraction: Double) -> Color {
        let index = min(progressScale.count - 1, max(0, Int((fraction * Double(progressScale.count)).rounded(.down))))
        return progressScale[fraction >= 1 ? progressScale.count - 1 : index]
    }

    public static let cornerTile: CGFloat = 22
    public static let cornerButton: CGFloat = 26
    public static let buttonHeight: CGFloat = 56
    public static let avatar: CGFloat = 80

    private static func dynamic(light: UInt32, dark: UInt32) -> Color {
        Color(uiColor: UIColor { traits in
            UIColor(hex: traits.userInterfaceStyle == .dark ? dark : light)
        })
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
