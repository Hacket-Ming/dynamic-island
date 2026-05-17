import AppKit

// Top-level executable code runs on the main thread; bridge to the main
// actor explicitly so we can construct the @MainActor-isolated AppDelegate.
MainActor.assumeIsolated {
    let app = NSApplication.shared
    let delegate = AppDelegate()
    app.delegate = delegate
    // Accessory: no Dock icon, no menu bar entry of our own, but still gets
    // run-loop / event delivery (needed for window mouse events).
    app.setActivationPolicy(.accessory)
    app.run()
}
