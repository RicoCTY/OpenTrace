import SwiftUI
import WTDesignSystem

public struct OnboardingView: View {
    var onContinue: () -> Void
    @State private var page = 0
    private let pages: [(String, String, String)] = [
        ("Walk Hong Kong together", "Colour in the districts you have actually walked.", "IconExplore"),
        ("Plans that fit the weather", "A walk, the MTR, or the bus, with toilets and cool malls along the way.", "IconPlan"),
        ("Only while you are walking", "Location is used during a walk you start. We store city blocks, not a GPS trace.", "IconWalk"),
    ]
    public init(onContinue: @escaping () -> Void) { self.onContinue = onContinue }
    public var body: some View {
        VStack(alignment: .leading, spacing: 24) {
            Spacer()
            Image(pages[page].2, bundle: .main)
                .resizable()
                .scaledToFit()
                .frame(width: 96, height: 96)
                .accessibilityHidden(true)
            LargeTitleHeader(pages[page].0, subtitle: pages[page].1)
            Spacer()
            PrimaryButton(page == pages.count - 1 ? "Continue" : "Next") {
                if page < pages.count - 1 { page += 1 } else { onContinue() }
            }
        }
        .padding(24)
        .background(Theme.background)
    }
}
