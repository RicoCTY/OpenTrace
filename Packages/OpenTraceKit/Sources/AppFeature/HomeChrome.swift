import Observation
import SwiftUI

/// How far the home header and bottom bar have slid away: 0 is fully shown, 1 is fully hidden.
///
/// Works like X: the bars follow the finger point for point, then snap open or closed when the
/// scroll comes to rest. Only the two bar views read `progress`, so a scroll frame redraws the
/// bars and nothing else, and the feed underneath never changes size.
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
        withAnimation(.smooth(duration: 0.2)) { progress = target }
    }

    func reveal(animated: Bool = true) {
        guard progress != 0 else { return }
        if animated {
            withAnimation(.smooth(duration: 0.2)) { progress = 0 }
        } else {
            progress = 0
        }
    }

    private func set(_ value: CGFloat) {
        if progress != value { progress = value }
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

extension View {
    /// Feeds this list's scrolling into the home bars while it is the visible page.
    func tracksHomeChrome(_ chrome: HomeChrome, active: Bool, distance: CGFloat) -> some View {
        onScrollGeometryChange(for: ScrollSample.self, of: ScrollSample.init) { old, new in
            guard active else { return }
            chrome.track(from: old, to: new, distance: distance)
        }
        .onScrollPhaseChange { _, phase in
            guard active, phase == .idle else { return }
            chrome.settle()
        }
    }
}

/// The home header slides up out of its own frame. Its frame never changes, so the feed keeps its layout.
struct HomeTopBar<Content: View>: View {
    let chrome: HomeChrome
    var height: CGFloat
    @ViewBuilder var content: Content

    var body: some View {
        let progress = chrome.progress
        content
            .offset(y: -progress * height)
            .clipped()
            .allowsHitTesting(progress < 0.5)
            .accessibilityHidden(progress >= 1)
    }
}

/// The bottom bar slides down off the screen on Home.
struct HomeBottomBar<Content: View>: View {
    let chrome: HomeChrome
    var distance: CGFloat
    @ViewBuilder var content: Content

    var body: some View {
        let progress = chrome.progress
        content
            .offset(y: progress * distance)
            .allowsHitTesting(progress < 0.5)
            .accessibilityHidden(progress >= 1)
    }
}
