import AppKit
import SwiftUI
import Combine

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {

    private var panel: IslandPanel!
    private var hostingController: NSHostingController<RootView>!
    private var state: IslandState!
    private var socket: SocketServer!
    private var prefs: Preferences!
    private var statusMenu: StatusMenu!
    private var cancellables: Set<AnyCancellable> = []

    // When the user clicks "临时显示一下" we briefly force the panel visible.
    // This timer reverts back to auto-hide behavior after a short interval.
    private var peekTimer: Timer?
    private var peeking = false

    func applicationDidFinishLaunching(_ note: Notification) {
        prefs = Preferences.shared
        state = IslandState()
        panel = IslandPanel()

        // NSHostingController + .preferredContentSize lets SwiftUI's intrinsic
        // size drive the window size.
        let controller = NSHostingController(rootView: RootView(state: state))
        controller.sizingOptions = [.preferredContentSize]
        hostingController = controller
        panel.contentViewController = controller

        // Status-bar menu (the only persistent affordance, since LSUIElement
        // hides the Dock icon).
        statusMenu = StatusMenu(prefs: prefs) { [weak self] in
            self?.peek()
        }

        // Position now, but don't show until something is happening (or the
        // user toggled always-visible).
        panel.recenter()
        updateVisibility()

        NotificationCenter.default.addObserver(
            self,
            selector: #selector(panelResized),
            name: NSWindow.didResizeNotification,
            object: panel
        )
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(screensChanged),
            name: NSApplication.didChangeScreenParametersNotification,
            object: nil
        )

        // Recompute visibility whenever state or preference changes.
        // receive(on: RunLoop.main) defers to the next runloop tick so
        // we see the *post-set* values (@Published fires in willSet).
        Publishers.MergeMany([
            state.$display.map { _ in () }.eraseToAnyPublisher(),
            prefs.$alwaysVisible.map { _ in () }.eraseToAnyPublisher(),
        ])
        .receive(on: RunLoop.main)
        .sink { [weak self] _ in
            // Combine doesn't statically know RunLoop.main = main actor; the
            // assumeIsolated keeps the call from hopping unnecessarily.
            MainActor.assumeIsolated {
                self?.updateVisibility()
            }
        }
        .store(in: &cancellables)

        startSocket()
    }

    func applicationWillTerminate(_ note: Notification) {
        socket?.stop()
    }

    // MARK: - Visibility

    private func updateVisibility() {
        let isIdle = (state.display == .idle)
        let shouldShow = peeking || prefs.alwaysVisible || !isIdle

        if shouldShow {
            if !panel.isVisible {
                panel.orderFrontRegardless()
                panel.recenter()
            }
        } else {
            if panel.isVisible {
                panel.orderOut(nil)
            }
        }
    }

    private func peek() {
        peeking = true
        updateVisibility()
        peekTimer?.invalidate()
        peekTimer = Timer.scheduledTimer(withTimeInterval: 2.5, repeats: false) { [weak self] _ in
            // Timer fires on the main runloop; tell the compiler that.
            MainActor.assumeIsolated {
                self?.peeking = false
                self?.updateVisibility()
            }
        }
    }

    @objc private func panelResized() {
        panel.recenter()
    }

    @objc private func screensChanged() {
        panel.recenter()
    }

    // MARK: - Socket wiring

    private func startSocket() {
        let server = SocketServer { [weak self] event, reply in
            // SocketServer hops to DispatchQueue.main before calling us, so
            // we're on the main thread — assumeIsolated is a runtime check,
            // not a workaround.
            MainActor.assumeIsolated {
                self?.state.handle(event, reply: reply)
            }
        }
        self.socket = server
        do {
            try server.start()
        } catch {
            NSLog("dynamic-island: failed to start socket server: \(error)")
            let alert = NSAlert()
            alert.messageText = "Dynamic Island couldn't start its socket"
            alert.informativeText = "\(error)\n\nPath: \(WireConstants.defaultSocketPath)"
            alert.alertStyle = .warning
            alert.runModal()
        }
    }
}

// Thin SwiftUI root so the controller's generic parameter is stable and the
// hosting controller can be stored as a typed property.
private struct RootView: View {
    @ObservedObject var state: IslandState
    var body: some View {
        IslandView(state: state)
    }
}
