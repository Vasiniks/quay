import AppKit
import Combine
import SwiftUI

/// What the island is currently showing. Drives content; the frame follows
/// via springs.
enum IslandPhase: Equatable {
    case collapsed
    case toast(PortEvent)
    case expanded
}

/// Shared, observable state the SwiftUI side reads.
@MainActor
final class EdgeModel: ObservableObject {
    @Published var phase: IslandPhase = .collapsed
    /// 0…1 how close the pointer is to the collapsed pill ("magnetism").
    @Published var approach: CGFloat = 0
    /// Bumped to ask the dashboard to focus its search field.
    @Published var focusSearchToken = 0
    @Published var isDraggingPill = false
    /// Full-size dashboard dimensions for the current screen.
    @Published var dashboardSize = CGSize(width: 820, height: 540)

    var isExpanded: Bool { phase == .expanded }

    // Intents wired up by the controller (views never touch the window).
    var expand: (_ sticky: Bool) -> Void = { _ in }
    var collapse: () -> Void = {}
    var dragPill: (_ changed: Bool) -> Void = { _ in }
}

/// Critically-damped-ish spring on one scalar. Interruptible by construction:
/// retargeting keeps position AND velocity, so a reversal mid-flight curves
/// back instead of restarting (the Dynamic Island property).
struct Spring {
    var value: CGFloat
    var velocity: CGFloat = 0
    var target: CGFloat

    init(_ v: CGFloat) { value = v; target = v }

    /// response: seconds for one period; damping: 1 = no overshoot.
    mutating func step(dt: CGFloat, response: CGFloat, damping: CGFloat) {
        let k = pow(2 * .pi / response, 2)
        let c = 4 * .pi * damping / response
        // Semi-implicit Euler, sub-stepped for stability at any frame rate.
        let n = max(1, Int(ceil(dt / (1.0 / 240.0))))
        let h = dt / CGFloat(n)
        for _ in 0..<n {
            let a = -k * (value - target) - c * velocity
            velocity += a * h
            value += velocity * h
        }
    }

    var settled: Bool { abs(value - target) < 0.05 && abs(velocity) < 0.5 }

    mutating func snap() { value = target; velocity = 0 }
}

/// Owns the panel frame. One 60Hz loop, fixed order every tick:
///  1. read the pointer → decide phase (open / peek / leave),
///  2. compute the target rect for that phase,
///  3. advance four springs (x, y, w, h) and set the frame.
///
/// Mechanism lineage (from icantkeeptrackofmyais): a non-activating panel
/// that the loop sizes directly while SwiftUI just fills whatever it's given;
/// an edge-push trigger; a hover rect with padding identical on enter and
/// leave; a leave grace; a latch so a closing panel can't flap back open
/// under a stationary cursor. Quay replaces the eased width with springs so
/// the pill → toast → dashboard morph is interruptible in every direction.
@MainActor
final class EdgeController {
    let panel: EdgePanel
    let model: EdgeModel
    let store: PortStore

    private var timer: Timer?
    private var lastTick = CACurrentMediaTime()
    private var cy = Spring(0), w = Spring(20), h = Spring(76), right = Spring(0)
    private var response: CGFloat = 0.4
    private var damping: CGFloat = 0.8
    private var placedOnce = false
    private var cachedScreen: NSScreen?
    private var cachedVisible: NSRect?
    private var springsSettled: Bool { placedOnce && cy.settled && w.settled && h.settled && right.settled }

    // Geometry
    private let pillWidth: CGFloat = 20
    private let pillPeekWidth: CGFloat = 26
    private let pillHeight: CGFloat = 44
    private let toastSize = CGSize(width: 240, height: 38)
    private let expandedMargin: CGFloat = 8

    // Pointer state
    /// The pointer has been over the open dashboard at least once. Until then
    /// (opened from the hotkey, cursor elsewhere) leaving can't mean anything.
    private var pointerVisited = false
    private var seenLayoutRevision = 0
    /// Clicked or typed in it: still collapses when you leave, just less eagerly.
    private var interacted = false
    private var hoverSince: Date?
    private var outsideSince: Date?
    private var openedAt = Date.distantPast
    private var waitingForPointerToLeave = false
    private var toastUntil = Date.distantPast
    private var menuTracking = false
    private var dragGrabDY: CGFloat?

    /// Vertical position of the pill, 0 bottom … 1 top of the visible frame.
    private var fraction: CGFloat {
        get { CGFloat(store.tabPosition) }
        set { store.tabPosition = Double(newValue) }
    }

    init(panel: EdgePanel, model: EdgeModel, store: PortStore) {
        self.panel = panel
        self.model = model
        self.store = store
        model.expand = { [weak self] sticky in self?.expand(sticky: sticky) }
        model.collapse = { [weak self] in self?.collapse() }
        model.dragPill = { [weak self] changed in self?.dragPill(changed: changed) }
        panel.onBecameKey = { [weak self] in
            // Clicking into the dashboard means you're working in it: stop
            // treating it as a hover peek that vanishes when the pointer drifts.
            guard let self, self.model.isExpanded else { return }
            self.interacted = true
        }
        NotificationCenter.default.addObserver(forName: NSMenu.didBeginTrackingNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.menuTracking = true }
        }
        NotificationCenter.default.addObserver(forName: NSMenu.didEndTrackingNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.menuTracking = false
                self?.outsideSince = nil
            }
        }
        NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.placedOnce = false
                self?.cachedVisible = nil
            }
        }
    }

    func start() {
        setTickRate(fast: true)
        panel.orderFrontRegardless()
    }

    /// 60Hz while anything can move; 10Hz at rest, which is still plenty to
    /// notice a cursor heading for the edge (it then switches up instantly).
    private var fastTicks = false
    private func setTickRate(fast: Bool) {
        guard timer == nil || fast != fastTicks else { return }
        fastTicks = fast
        timer?.invalidate()
        let interval = fast ? 1.0 / 60.0 : 1.0 / 10.0
        let t = Timer(timeInterval: interval, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
        t.tolerance = fast ? 0 : 0.02
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    // MARK: Public intents

    func expand(sticky: Bool) {
        if sticky { interacted = true }
        guard !model.isExpanded else { return }
        if !sticky { interacted = false }
        pointerVisited = pointerInside(pad: 14)
        menuTracking = false
        openedAt = Date()
        outsideSince = nil
        store.clearEvents()
        setPhase(.expanded)
        store.refresh()
    }

    func collapse() {
        guard model.phase != .collapsed else { return }
        let wasExpanded = model.isExpanded
        setPhase(.collapsed)
        if wasExpanded {
            // If the cursor is still sitting on the edge, don't spring back
            // open under it: wait until it has left once.
            waitingForPointerToLeave = true
            if panel.isKeyWindow {
                // Hand the keyboard back to the app you were in.
                NSWorkspace.shared.frontmostApplication?.activate(options: [])
            }
        }
    }

    func toggleFromHotkey() {
        if model.isExpanded {
            collapse()
        } else {
            expand(sticky: true)
            panel.makeKey()
            model.focusSearchToken += 1
        }
    }

    func handleOutsideClick() {
        guard model.isExpanded, !store.pinned, !pointerInside(pad: 0) else { return }
        collapse()
    }

    /// Pill drag: move the dock position vertically.
    func dragPill(changed: Bool) {
        guard let vf = screenFrame() else { return }
        let mouse = NSEvent.mouseLocation
        if changed {
            if dragGrabDY == nil { dragGrabDY = mouse.y - panel.frame.midY }
            model.isDraggingPill = true
            let mid = mouse.y - (dragGrabDY ?? 0)
            let span = vf.height - pillHeight
            fraction = max(0, min(1, (mid - pillHeight / 2 - vf.minY) / max(1, span)))
        } else {
            dragGrabDY = nil
            model.isDraggingPill = false
            waitingForPointerToLeave = true
        }
    }

    // MARK: Loop

    private func tick() {
        let now = CACurrentMediaTime()
        let dt = CGFloat(min(1.0 / 20.0, max(1.0 / 240.0, now - lastTick)))
        lastTick = now

        // Idle: collapsed, at rest, cursor nowhere near the edge → slow loop.
        let idle = model.phase == .collapsed && springsSettled && model.approach == 0
            && !model.isDraggingPill && store.pendingEvents.isEmpty
            && (screenFrame().map { $0.maxX - NSEvent.mouseLocation.x > 160 } ?? true)
        setTickRate(fast: !idle)
        if idle { return }

        updatePointer()
        updateToasts()
        store.isVisible = model.isExpanded
        guard let target = targetRect() else { return }

        cy.target = target.midY
        right.target = target.maxX
        w.target = target.width; h.target = target.height
        if !placedOnce {
            cy.snap(); w.snap(); h.snap(); right.snap()
            placedOnce = true
        }
        if model.isDraggingPill {
            // Direct manipulation tracks the cursor 1:1, no spring lag.
            cy.snap(); right.snap()
        }
        cy.step(dt: dt, response: response, damping: damping)
        w.step(dt: dt, response: response, damping: damping)
        h.step(dt: dt, response: response, damping: damping)
        // The wall offset never overshoots: an island poking past the screen edge looks broken.
        right.step(dt: dt, response: response, damping: 1)
        // The right edge is glued to the wall for the whole morph: x is derived
        // from width, never sprung on its own, so a bouncy width can't pull
        // the island off the edge (only the small dashboard margin eases in). Height grows symmetrically about a sprung
        // centre, which is what makes it read as one object swelling.
        let width = max(4, w.value), height = max(4, h.value)
        var frame = NSRect(x: right.value - width, y: cy.value - height / 2, width: width, height: height)
        frame = frame.integral

        if frame != panel.frame {
            panel.setFrame(frame, display: true)
            panel.invalidateShadow()
        }
    }

    private func setPhase(_ p: IslandPhase) {
        switch p {
        case .expanded: response = 0.46; damping = 0.80
        case .toast: response = 0.40; damping = 0.74
        case .collapsed: response = 0.34; damping = model.isExpanded ? 0.94 : 0.82
        }
        withAnimation(p == .expanded ? .smooth(duration: 0.32) : .smooth(duration: 0.22)) {
            model.phase = p
        }
    }

    // MARK: Geometry

    /// Main display's visible frame, cached: NSScreen queries are costly at
    /// 60Hz. Invalidated on screen-parameter changes (and periodically, since
    /// Dock show/hide changes visibleFrame without that notification).
    private var screenCheckedAt = 0.0
    private func screenFrame() -> NSRect? {
        let now = CACurrentMediaTime()
        if cachedVisible == nil || now - screenCheckedAt > 2 {
            cachedScreen = NSScreen.screens.first ?? NSScreen.main
            cachedVisible = cachedScreen?.visibleFrame
            screenCheckedAt = now
        }
        return cachedVisible
    }

    private func pillCenterY(_ vf: NSRect) -> CGFloat {
        vf.minY + pillHeight / 2 + fraction * (vf.height - pillHeight)
    }

    private func targetRect() -> NSRect? {
        guard let vf = screenFrame() else { return nil }
        let cy = pillCenterY(vf)
        switch model.phase {
        case .collapsed:
            let width = pillWidth + (pillPeekWidth - pillWidth) * model.approach
            return NSRect(x: vf.maxX - width, y: cy - pillHeight / 2, width: width, height: pillHeight)
        case .toast:
            return NSRect(x: vf.maxX - toastSize.width, y: cy - toastSize.height / 2,
                          width: toastSize.width, height: toastSize.height)
        case .expanded:
            let size = dashboardSize(vf)
            let m = expandedMargin
            var y: CGFloat
            switch store.panelPosition {
            case .center: y = vf.midY - size.height / 2
            case .tab: y = cy - size.height / 2
            case .top: y = vf.maxY - m - size.height
            case .bottom: y = vf.minY + m
            }
            y = max(vf.minY + m, min(y, vf.maxY - m - size.height))
            return NSRect(x: vf.maxX - m - size.width, y: y, width: size.width, height: size.height)
        }
    }

    private func maxDashboardHeight(_ vf: NSRect) -> CGFloat {
        min(CGFloat(store.panelLength), vf.height - 2 * expandedMargin)
    }

    /// Visible row count, refreshed at most 5×/s (it's a filter + sort).
    private var rowCount = 0
    private var rowCountAt = 0.0
    private func currentRowCount() -> Int {
        let now = CACurrentMediaTime()
        if now - rowCountAt > 0.2 {
            rowCount = store.visibleSockets.count
            rowCountAt = now
        }
        return rowCount
    }

    private func dashboardSize(_ vf: NSRect) -> CGSize {
        // Fit the content: 46pt bar + 28pt rows + padding; taller when the
        // inspector is open so its details have room.
        let rows = currentRowCount()
        // top bar 46 + column header 26 + rows 30 + bottom pad 6 + status 24 (+ hairlines)
        var h: CGFloat = 46 + 26 + CGFloat(max(rows, 1)) * 30 + 6 + 25 + (rows == 0 ? 60 : 0)
        if store.selectedPID != nil { h = max(h, 520) }
        if store.showSettings { h = max(h, 660) }
        if !store.fitToContent { h = .infinity }
        h = max(200, min(h, maxDashboardHeight(vf)))
        let s = CGSize(width: max(520, min(CGFloat(store.panelWidth), vf.width - 60)), height: h)
        if model.dashboardSize != s { model.dashboardSize = s }
        return s
    }

    // MARK: Pointer

    private func pointerInside(pad: CGFloat) -> Bool {
        guard let t = targetRect() else { return false }
        return t.insetBy(dx: -pad, dy: -pad).contains(NSEvent.mouseLocation)
    }

    private func updatePointer() {
        guard let vf = screenFrame() else { return }
        let m = NSEvent.mouseLocation
        let cy = pillCenterY(vf)

        switch model.phase {
        case .collapsed, .toast:
            if model.isDraggingPill { hoverSince = nil; return }
            let bandHalf = (model.phase == .collapsed ? pillHeight : toastSize.height) / 2
            let dx = vf.maxX - m.x
            let dy = abs(m.y - cy)
            let onScreen = cachedScreen.map { NSMouseInRect(m, $0.frame, false) } ?? true
            // Magnetism: the pill leans toward a cursor that's heading for it.
            let near = onScreen && dx >= -2 && dx < 120 && dy < bandHalf + 80
            var approach: CGFloat = 0
            if near {
                let fx = 1 - max(0, dx) / 120
                let fy = 1 - max(0, dy - bandHalf) / 80
                approach = max(0, min(1, fx * fy))
                approach = approach * approach
            }
            if abs(model.approach - approach) > 0.01 { model.approach = approach }

            let inPill = pointerInside(pad: 3)
            let atEdge = onScreen && dx <= 2 && dy <= bandHalf + 28
            if !inPill && !atEdge { waitingForPointerToLeave = false }
            guard !waitingForPointerToLeave else { hoverSince = nil; return }
            if NSEvent.pressedMouseButtons != 0 { hoverSince = nil; return }
            if atEdge {
                // Pushing into the wall is unambiguous intent: open now.
                expand(sticky: false)
            } else if inPill {
                let since = hoverSince ?? Date()
                hoverSince = since
                // A dwell so a cursor passing over the pill on its way to a
                // scrollbar doesn't detonate a 900px dashboard — and so the
                // pill can be grabbed and dragged before it opens.
                if Date().timeIntervalSince(since) > 0.32 { expand(sticky: false) }
            } else {
                hoverSince = nil
            }

        case .expanded:
            if model.approach != 0 { model.approach = 0 }
            // A layout change just moved the panel: don't count the cursor as
            // having left until it has been over the new frame.
            if store.layoutRevision != seenLayoutRevision {
                seenLayoutRevision = store.layoutRevision
                pointerVisited = false
            }
            let inside = pointerInside(pad: 14)
            if inside { pointerVisited = true }
            // Only pinning keeps it open regardless of the pointer. Clicking
            // inside no longer latches it open forever (that was the "it just
            // stays there" bug); it only lengthens the grace period.
            guard !store.pinned, pointerVisited else { outsideSince = nil; return }
            guard Date().timeIntervalSince(openedAt) > 0.35 else { outsideSince = nil; return }
            if inside { outsideSince = nil; return }
            // A menu popped out of the panel is still the panel; so is a drag
            // (text selection) that started inside. Both pause the countdown.
            if menuTracking || NSEvent.pressedMouseButtons != 0 { outsideSince = nil; return }
            let since = outsideSince ?? Date()
            outsideSince = since
            let grace = interacted ? 0.6 : 0.28
            if Date().timeIntervalSince(since) > grace { collapse() }
        }
    }

    // MARK: Toasts

    private func updateToasts() {
        switch model.phase {
        case .expanded:
            // You're looking at the list already; don't replay these as toasts later.
            if !store.pendingEvents.isEmpty { store.clearEvents() }
            return
        case .toast:
            if Date() > toastUntil {
                if let next = store.popEvent() {
                    showToast(next)
                } else {
                    setPhase(.collapsed)
                }
            }
        case .collapsed:
            guard !model.isDraggingPill, model.approach < 0.2, let ev = store.popEvent() else { return }
            showToast(ev)
        }
    }

    private func showToast(_ ev: PortEvent) {
        toastUntil = Date().addingTimeInterval(ev.kind == .opened ? 3.2 : 2.2)
        setPhase(.toast(ev))
    }
}
