import SwiftUI
import UIKit

public enum Theme {
    public static let brand = dynamic(light: 0x1A5CFF, dark: 0x1A5CFF)
    public static let brandText = dynamic(light: 0x1A5CFF, dark: 0x7AA2FF)
    public static let brandSubtle = dynamic(light: 0xEAF1FF, dark: 0x14213D)
    public static let background = dynamic(light: 0xFFFFFF, dark: 0x000000)
    public static let surface = dynamic(light: 0xF3F3F3, dark: 0x1C1C1E)
    public static let surfaceElevated = dynamic(light: 0xFFFFFF, dark: 0x2C2C2E)
    public static let textPrimary = dynamic(light: 0x000000, dark: 0xFFFFFF)
    public static let textSecondary = dynamic(light: 0x6B6B6B, dark: 0xA0A0A0)
    public static let separator = dynamic(light: 0xE2E2E2, dark: 0x38383A)
    public static let success = Color(hex: 0x0E8345)
    public static let warningText = Color(hex: 0xB26A00)
    public static let warningFill = Color(hex: 0xFFB020)
    public static let danger = Color(hex: 0xD92D20)
    public static let onBrand = Color.white
    public static let fog = Color(white: 0.45).opacity(0.45)

    public static let progressScale: [Color] = [
        Color(hex: 0xEAF1FF),
        Color(hex: 0xB8CEFF),
        Color(hex: 0x7AA2FF),
        Color(hex: 0x1A5CFF),
        Color(hex: 0x0B2F8F),
    ]

    public static func progressColor(for fraction: Double) -> Color {
        let index = min(progressScale.count - 1, max(0, Int((fraction * Double(progressScale.count)).rounded(.down))))
        return progressScale[fraction >= 1 ? progressScale.count - 1 : index]
    }

    public static let cornerTile: CGFloat = 12
    public static let cornerButton: CGFloat = 10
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
    public static let spring = Animation.spring(duration: 0.25)
}
