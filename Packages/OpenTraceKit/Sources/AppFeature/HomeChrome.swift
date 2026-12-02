import Observation
import SwiftUI

/// How far the home header has slid away and the tab bar has shrunk: 0 is fully open, 1 is fully collapsed.
///
/// The bars follow the finger point for point, then snap open or closed when the scroll comes
/// to rest. Only the two bar views read `progress`, so a scroll frame redraws the bars and
/// nothing else, and the feed underneath never changes size.
@Observable
@MainActor
final class HomeChrome {
    private(set) var progress: CGFloat = 0

    func track(from old: ScrollSample, to new: ScrollSample, distance: CGFloat) {
        guard distance > 0 else { return }
        if new.offset <= 0 {
            set(0)
            return
        }
        let delta = new.offset - old.offset
        // Big jumps come from content loading or a page swap, not from the finger.
        guard abs(delta) < 120 else { return }
        // Rubber-banding past the end would otherwise pull the bars back in.
        guard new.offset < new.maxOffset, old.offset < old.maxOffset else { return }
        set(min(1, max(0, progress + delta / distance)))
    }

    func settle() {
        let target: CGFloat = progress > 0.5 ? 1 : 0
        guard target != progress else { return }
        withAnimation(.smooth(duration: 0.3)) { progress = target }
    }

    func reveal(animated: Bool = true) {
        guard progress != 0 else { return }
        if animated {
            withAnimation(.smooth(duration: 0.3)) { progress = 0 }
        } else {
            progress = 0
        }
    }

    private func set(_ value: CGFloat) {
        if abs(progress - value) > 0.0005 { progress = value }
    }
}

/// Scroll position measured from the top of the content, and the furthest it can go.
struct ScrollSample: Equatable {
    var offset: CGFloat
    var maxOffset: CGFloat

    init(_ geometry: ScrollGeometry) {
        let insets = geometry.contentInsets
        offset = geometry.contentOffset.y + insets.top
        maxOffset = max(0, geometry.contentSize.height + insets.top + insets.bottom - geometry.containerSize.height)
    }
}

private struct TrackChromeModifier: ViewModifier {
    @Environment(\.tabBarShrink) private var tabBarShrink
    let chrome: HomeChrome?
    var active: Bool
    var distance: CGFloat
    var shrinkTabBar: Bool
    var onOffset: ((CGFloat) -> Void)?

    func body(content: Content) -> some View {
        content
            .onScrollGeometryChange(for: ScrollSample.self, of: ScrollSample.init) { old, new in
                onOffset?(new.offset)
                if shrinkTabBar {
                    tabBarShrink?.track(from: old, to: new, distance: 60)
                }
                if active, let chrome {
                    chrome.track(from: old, to: new, distance: distance)
                }
            }
            .onScrollPhaseChange { _, phase in
                guard phase == .idle else { return }
                if shrinkTabBar { tabBarShrink?.settle() }
                if active { chrome?.settle() }
            }
    }
}

/// Isolates observation of `chrome.progress` to just the vertical offset so scroll frames
/// do not re-evaluate the enclosing screen or its scroll view.
private struct ChromeOffsetModifier: ViewModifier {
    let chrome: HomeChrome
    var base: CGFloat
    var travel: CGFloat

    func body(content: Content) -> some View {
        content.offset(y: base - chrome.progress * travel)
    }
}

extension View {
    /// Feeds this list's scrolling into the home bars while it is the visible page.
    func tracksHomeChrome(
        _ chrome: HomeChrome,
        active: Bool,
        distance: CGFloat,
        shrinksTabBar: Bool = false,
        onOffset: ((CGFloat) -> Void)? = nil
    ) -> some View {
        modifier(TrackChromeModifier(
            chrome: chrome,
            active: active,
            distance: distance,
            shrinkTabBar: shrinksTabBar,
            onOffset: onOffset
        ))
    }

    /// Shrinks the tab bar while this list scrolls down and grows it back on the way up, as on Home.
    func shrinksTabBar() -> some View {
        modifier(TrackChromeModifier(
            chrome: nil,
            active: false,
            distance: 0,
            shrinkTabBar: true,
            onOffset: nil
        ))
    }

    func chromeOffset(_ chrome: HomeChrome, base: CGFloat = 0, travel: CGFloat) -> some View {
        modifier(ChromeOffsetModifier(chrome: chrome, base: base, travel: travel))
    }
}

extension EnvironmentValues {
    /// Shrinks the glass tab bar while a page other than Home scrolls down.
    @Entry var tabBarShrink: HomeChrome?
}

/// Slides a single header bar out of its own frame as `chrome` collapses.
struct ChromeSlideBar<Content: View>: View {
    let chrome: HomeChrome
    var height: CGFloat
    @ViewBuilder var content: Content

    var body: some View {
        let progress = chrome.progress
        content
            .offset(y: -progress * height)
            .frame(height: height, alignment: .top)
            .clipped()
            .allowsHitTesting(progress < 0.5)
            .accessibilityHidden(progress >= 1)
    }
}

/// Reserves the space under a page where the glass tab bar floats.
struct TabBarClearance: ViewModifier {
    var active: Bool
    var height: CGFloat

    func body(content: Content) -> some View {
        content.safeAreaInset(edge: .bottom, spacing: 0) {
            if active {
                Color.clear
                    .frame(height: height)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
        }
    }
}

/// The home header slides up out of its own frame, and the pinned row under it rides along.
/// Both move as one view with one offset, so no gap can open between them. The frame never
/// changes, so the feed keeps its layout.
struct HomeTopBar<Header: View, Pinned: View>: View {
    let chrome: HomeChrome
    var height: CGFloat
    @ViewBuilder var header: Header
    @ViewBuilder var pinned: Pinned

    var body: some View {
        let progress = chrome.progress
        VStack(spacing: 0) {
            header
                .allowsHitTesting(progress < 0.5)
                .accessibilityHidden(progress >= 1)
            pinned
        }
        .offset(y: -progress * height)
        .clipped()
    }
}