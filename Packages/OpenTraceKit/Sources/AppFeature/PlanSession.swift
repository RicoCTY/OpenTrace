import Foundation
import Observation
import WTCore

/// The AI tab's Plan answers, the routes on offer and any reply still being written.
/// The root view owns it, so leaving the tab while routes are being made doesn't lose them.
@MainActor
@Observable
final class PlanSession {
    var mode: PlannerMode = .chat
    var brief = PlanBrief()
    var offers: [Itinerary] = []
    var offerPage = 0
    var offering = false
    var offerNote: String?
    /// The chat whose reply hasn't arrived yet.
    var pendingChat: UUID?
    /// The request writing that reply, so Stop can cancel it.
    @ObservationIgnored var chatTask: Task<Void, Never>?
}
