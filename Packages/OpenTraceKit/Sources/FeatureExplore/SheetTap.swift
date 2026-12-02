import SwiftUI

/// Remembers when the sheet was last dragged, so a finger that moved the sheet doesn't also press what it started on.
/// A plain class on purpose: the drag and the tap end in the same instant, before SwiftUI state would update.
final class SheetTapGate {
    var dragging = false
    var sheetAtTop = true
    private var releasedAt = Date.distantPast

    func dragEnded() {
        dragging = false
        releasedAt = Date()
    }

    var allowsTap: Bool {
        !dragging && Date().timeIntervalSince(releasedAt) > 0.3
    }
}

extension EnvironmentValues {
    @Entry var sheetTapGate: SheetTapGate?
}

/// Buttons inside the map sheet. They fire on a clean tap only: never at the end of a scroll or a sheet drag.
struct SheetTap: PrimitiveButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        SheetTapBody(configuration: configuration)
    }
}

private struct SheetTapBody: View {
    let configuration: PrimitiveButtonStyleConfiguration
    @Environment(\.sheetTapGate) private var gate

    var body: some View {
        configuration.label
            .contentShape(Rectangle())
            .onTapGesture {
                guard gate?.allowsTap ?? true else { return }
                configuration.trigger()
            }
    }
}
