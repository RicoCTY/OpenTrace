import SwiftUI

/// The temperature capsule used on Home and on the map. On the map it floats with a shadow.
public struct WeatherPill: View {
    let text: String
    let warning: Bool
    var floating: Bool

    public init(_ text: String, warning: Bool = false, floating: Bool = false) {
        self.text = text
        self.warning = warning
        self.floating = floating
    }

    public var body: some View {
        HStack(spacing: 4) {
            Image(systemName: warning ? "exclamationmark.triangle.fill" : "cloud.sun")
                .symbolRenderingMode(.multicolor)
            Text(text).monospacedDigit()
        }
        .font(.subheadline.weight(.semibold))
        .foregroundStyle(Theme.textPrimary)
        .padding(.horizontal, 10)
        .frame(height: 32)
        .background(floating ? Theme.surfaceElevated : Theme.fill, in: Capsule())
        .shadow(color: floating ? Theme.cardShadow : .clear, radius: 10, y: 4)
        .accessibilityElement(children: .combine)
    }
}
