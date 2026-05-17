import AppKit
import Combine

// Menu-bar status item. Since LSUIElement=true hides the Dock icon, the
// status item is the only persistent way for the user to discover the app
// is running and to access the always-visible toggle / Quit.

@MainActor
final class StatusMenu: NSObject {
    private let statusItem: NSStatusItem
    private let prefs: Preferences
    private let onForceShow: () -> Void
    private var cancellables: Set<AnyCancellable> = []

    init(prefs: Preferences, onForceShow: @escaping () -> Void) {
        self.prefs = prefs
        self.onForceShow = onForceShow
        self.statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        super.init()

        if let button = statusItem.button {
            let image = NSImage(systemSymbolName: "oval.fill",
                                accessibilityDescription: "Dynamic Island")
            image?.isTemplate = true
            button.image = image
            button.toolTip = "Dynamic Island"
        }

        statusItem.menu = NSMenu()
        rebuild()

        // Re-render the checkmark whenever the toggle flips from anywhere
        // (e.g. defaults changed externally).
        prefs.$alwaysVisible
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in self?.rebuild() }
            .store(in: &cancellables)
    }

    private func rebuild() {
        guard let menu = statusItem.menu else { return }
        menu.removeAllItems()

        let toggle = NSMenuItem(title: "始终显示岛",
                                action: #selector(toggleAlwaysVisible),
                                keyEquivalent: "")
        toggle.target = self
        toggle.state = prefs.alwaysVisible ? .on : .off
        toggle.toolTip = "关闭时只在有任务或交互提示时显示"
        menu.addItem(toggle)

        let peek = NSMenuItem(title: "临时显示一下",
                              action: #selector(peek),
                              keyEquivalent: "")
        peek.target = self
        peek.toolTip = "把岛短暂显示出来，确认它在运行"
        menu.addItem(peek)

        menu.addItem(.separator())

        let socketInfo = NSMenuItem(
            title: "Socket: \(WireConstants.defaultSocketPath)",
            action: nil, keyEquivalent: ""
        )
        socketInfo.isEnabled = false
        menu.addItem(socketInfo)

        menu.addItem(.separator())

        let quit = NSMenuItem(title: "退出 Dynamic Island",
                              action: #selector(quit),
                              keyEquivalent: "q")
        quit.target = self
        menu.addItem(quit)
    }

    @objc private func toggleAlwaysVisible() {
        prefs.alwaysVisible.toggle()
    }

    @objc private func peek() {
        onForceShow()
    }

    @objc private func quit() {
        NSApp.terminate(nil)
    }
}
