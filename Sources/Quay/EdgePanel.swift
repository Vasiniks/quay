import AppKit
import SwiftUI

/// Hosting view that accepts the FIRST click and never sizes its window.
///
/// The panel is non-activating, so Quay is never the active app when you
/// click it — every click is a "first mouse", which AppKit swallows unless the
/// view opts in. Sizing is disabled because the edge controller is the only
/// thing allowed to set the window frame (one clock, no races).
final class FirstMouseHostingView<Content: View>: NSHostingView<Content> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    required init(rootView: Content) {
        super.init(rootView: rootView)
        sizingOptions = []
        translatesAutoresizingMaskIntoConstraints = true
        autoresizingMask = [.width, .height]
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("not used") }
}

/// Borderless, always-on-top, non-activating panel docked to the right edge.
///
/// Unlike a pure HUD, Quay's dashboard has a search field, so the panel MAY
/// become key — but only when clicked or summoned by hotkey. Hovering never
/// steals the keyboard from whatever you're typing in.
final class EdgePanel: NSPanel {
    var onBecameKey: (() -> Void)?

    init() {
        super.init(contentRect: NSRect(x: 0, y: 0, width: 20, height: 80),
                   styleMask: [.borderless, .nonactivatingPanel, .fullSizeContentView],
                   backing: .buffered, defer: false)
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true             // window-server shadow follows the island's alpha shape
        level = .statusBar
        collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]
        hidesOnDeactivate = false
        isMovableByWindowBackground = false
        animationBehavior = .none
        becomesKeyOnlyIfNeeded = false
        isReleasedWhenClosed = false
    }

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }

    override func becomeKey() {
        super.becomeKey()
        onBecameKey?()
    }
}
