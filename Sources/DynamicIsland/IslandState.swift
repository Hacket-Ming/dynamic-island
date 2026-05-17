import Foundation
import SwiftUI

// Source-of-truth for what the island renders. Driven by Events from
// SocketServer and by user taps on prompt buttons.
//
// Per-source status: each "source" (claude-code / codex / a script / etc.)
// has its own latest status entry. The displayed state is the most-recent
// non-idle entry, with newer timestamps winning ties. This lets two CLI
// tools push status concurrently without clobbering each other.
//
// Notifications: shown briefly, then we revert to the prior displayed state.
// Prompts: sticky — they override everything until the user clicks an
// option, presses Esc, or the source sends an explicit `dismiss` event.

@MainActor
final class IslandState: ObservableObject {

    // MARK: - Public model

    struct SourceStatus: Equatable {
        var state: StatusState
        var message: String?
        var updatedAt: Date
    }

    struct Notification: Equatable, Identifiable {
        let id = UUID()
        let source: String
        let title: String
        let body: String?
    }

    struct ActivePrompt: Equatable, Identifiable {
        let id: String        // matches Event.prompt(id:) — used for routing
        let source: String
        let title: String
        let options: [PromptOption]
    }

    enum Display: Equatable {
        case idle
        case working(source: String, message: String?)
        case notification(Notification)
        case prompt(ActivePrompt)
    }

    @Published private(set) var display: Display = .idle

    // MARK: - Internal state

    private var statuses: [String: SourceStatus] = [:]
    private var pendingNotification: Notification?
    private var notificationTimer: Timer?
    private var activePrompt: ActivePrompt?

    // promptId → reply handle (so button taps route back to the right sender)
    private var promptReplies: [String: SocketServer.ReplyHandle] = [:]

    // MARK: - Inbound

    func handle(_ event: Event, reply: SocketServer.ReplyHandle) {
        switch event {
        case .status(let source, let state, let message):
            statuses[source] = SourceStatus(
                state: state, message: message, updatedAt: Date()
            )
            recomputeDisplay()

        case .notification(let source, let title, let body, let ttlMs):
            let n = Notification(source: source, title: title, body: body)
            pendingNotification = n
            recomputeDisplay()
            scheduleNotificationDismiss(after: ttlMs ?? 3000)

        case .prompt(let source, let id, let title, let options):
            let p = ActivePrompt(id: id, source: source,
                                 title: title, options: options)
            activePrompt = p
            promptReplies[id] = reply
            recomputeDisplay()

        case .dismiss(let source, let id):
            if let id = id, activePrompt?.id == id {
                if source == nil || activePrompt?.source == source {
                    cancelActivePrompt(notify: false)
                }
            } else if id == nil && source != nil {
                statuses.removeValue(forKey: source!)
                recomputeDisplay()
            } else {
                pendingNotification = nil
                notificationTimer?.invalidate()
                notificationTimer = nil
                recomputeDisplay()
            }
        }
    }

    // MARK: - User actions (from the SwiftUI buttons)

    func answer(promptId: String, choice: String) {
        guard let prompt = activePrompt, prompt.id == promptId else { return }
        if let reply = promptReplies[promptId] {
            reply.send(.promptResponse(source: prompt.source,
                                       id: promptId,
                                       choice: choice))
        }
        finishPrompt(promptId: promptId)
    }

    func cancelActivePrompt(notify: Bool = true) {
        guard let prompt = activePrompt else { return }
        if notify, let reply = promptReplies[prompt.id] {
            reply.send(.promptCancelled(source: prompt.source, id: prompt.id))
        }
        finishPrompt(promptId: prompt.id)
    }

    private func finishPrompt(promptId: String) {
        promptReplies.removeValue(forKey: promptId)
        activePrompt = nil
        recomputeDisplay()
    }

    // MARK: - Display selection

    private func recomputeDisplay() {
        if let prompt = activePrompt {
            display = .prompt(prompt)
            return
        }
        if let notif = pendingNotification {
            display = .notification(notif)
            return
        }

        // Most recent non-idle status wins.
        let active = statuses
            .filter { $0.value.state != .idle }
            .max(by: { $0.value.updatedAt < $1.value.updatedAt })

        if let (src, status) = active {
            display = .working(source: src, message: status.message)
        } else {
            display = .idle
        }
    }

    private func scheduleNotificationDismiss(after ms: Int) {
        notificationTimer?.invalidate()
        let interval = max(0.5, Double(ms) / 1000.0)
        notificationTimer = Timer.scheduledTimer(withTimeInterval: interval,
                                                 repeats: false) { [weak self] _ in
            Task { @MainActor in
                self?.pendingNotification = nil
                self?.recomputeDisplay()
            }
        }
    }
}

// MARK: - Source badge mapping (visual)

enum SourceBadge {
    static func initial(for source: String) -> String {
        let trimmed = source.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty { return "·" }
        return String(trimmed.prefix(1)).uppercased()
    }

    static func color(for source: String) -> Color {
        // Deterministic hash → hue. Same source always gets same color.
        var hash: UInt64 = 14695981039346656037
        for byte in source.utf8 {
            hash ^= UInt64(byte)
            hash &*= 1099511628211
        }
        let hue = Double(hash % 360) / 360.0
        return Color(hue: hue, saturation: 0.55, brightness: 0.95)
    }
}
