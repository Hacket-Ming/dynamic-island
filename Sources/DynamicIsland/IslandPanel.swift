import AppKit
import SwiftUI

// Borderless floating NSPanel pinned at top-center under the notch.
// Hosts the SwiftUI IslandView, animates to match its preferred size, and
// re-positions on screen-change notifications.

final class IslandPanel: NSPanel {

    // Vertical gap below the notch (or below the screen top on non-notch
    // Macs). Tuned so the island sits flush with the menu-bar baseline.
    private let topInset: CGFloat = 2

    private let minWidth: CGFloat = 140
    private let minHeight: CGFloat = 28

    init() {
        let initial = NSRect(x: 0, y: 0,
                             width: minWidth, height: minHeight)
        super.init(contentRect: initial,
                   styleMask: [.borderless, .nonactivatingPanel],
                   backing: .buffered,
                   defer: false)

        isFloatingPanel = true
        level = .statusBar
        collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary]
        backgroundColor = .clear
        isOpaque = false
        hasShadow = false
        hidesOnDeactivate = false
        becomesKeyOnlyIfNeeded = true
        isMovable = false
        ignoresMouseEvents = false
        animationBehavior = .none
    }

    // Borderless panels normally can't become key — but we need key
    // status briefly when a prompt is showing so its buttons receive
    // clicks. NSWindow returns false by default for borderless; override.
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }

    /// Apply a new content size and re-center under the notch in one shot.
    func resize(to size: CGSize, animated: Bool) {
        guard let screen = currentScreen() else { return }
        let width = max(size.width, minWidth)
        let height = max(size.height, minHeight)
        let origin = anchorOrigin(width: width,
                                  height: height,
                                  on: screen)
        let frame = NSRect(x: origin.x, y: origin.y,
                           width: width, height: height)
        setFrame(frame, display: true, animate: animated)
    }

    /// Recompute position only (no resize). Useful on screen-change events.
    func recenter() {
        guard let screen = currentScreen() else { return }
        let size = frame.size
        let origin = anchorOrigin(width: size.width,
                                  height: size.height,
                                  on: screen)
        setFrameOrigin(origin)
    }

    // MARK: - Positioning math

    /// Pick the screen the island should live on. Preference order:
    /// (1) screen containing the cursor, (2) main screen, (3) first screen.
    private func currentScreen() -> NSScreen? {
        let mouse = NSEvent.mouseLocation
        if let s = NSScreen.screens.first(where: { $0.frame.contains(mouse) }) {
            return s
        }
        return NSScreen.main ?? NSScreen.screens.first
    }

    /// Compute bottom-left origin in screen coords so that the panel is
    /// centered horizontally and its top edge sits flush with the bottom
    /// of the notch (or the top of the screen on non-notch Macs).
    private func anchorOrigin(width: CGFloat,
                              height: CGFloat,
                              on screen: NSScreen) -> NSPoint {
        let frame = screen.frame

        // Apple exposes the notch geometry as two "auxiliary" rects flanking
        // the notch. If either exists, their bottom edge is the menu-bar
        // bottom — pin the island just below that.
        let notchBottomY: CGFloat = {
            let l = screen.auxiliaryTopLeftArea?.minY
            let r = screen.auxiliaryTopRightArea?.minY
            switch (l, r) {
            case (let a?, let b?): return min(a, b)
            case (let a?, nil):    return a
            case (nil, let b?):    return b
            case (nil, nil):       return frame.maxY - menuBarHeight(screen)
            }
        }()

        let originX = frame.origin.x + (frame.width - width) / 2
        let originY = notchBottomY - height - topInset
        return NSPoint(x: originX, y: originY)
    }

    private func menuBarHeight(_ screen: NSScreen) -> CGFloat {
        // visibleFrame excludes the menu bar; (frame.maxY - visibleFrame.maxY)
        // is the menu bar height (typically 24 or 25pt depending on macOS).
        return screen.frame.maxY - screen.visibleFrame.maxY
    }
}
