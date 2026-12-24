import AppKit
import SwiftUI

final class IslandPanel: NSPanel {
    var step: (Int) -> Void = { _ in }
    var escape: () -> Void = {}
    private var lastScroll = Date.distantPast
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }
    override func animationResizeTime(_ newFrame: NSRect) -> TimeInterval { 0.18 }
    override var canBecomeKey: Bool { true }
    override func cancelOperation(_ sender: Any?) { escape() }
    override func sendEvent(_ event: NSEvent) {
        if event.type == .keyDown, event.keyCode == 53 {
            escape()
            return
        }
        if event.type == .scrollWheel, event.locationInWindow.y >= frame.height - 40 {
            let delta = event.scrollingDeltaY
            if abs(delta) > 0.5, event.momentumPhase.isEmpty, Date().timeIntervalSince(lastScroll) > 0.3 {
                step(delta < 0 ? 1 : -1)
                lastScroll = Date()
            }
            return
        }
        super.sendEvent(event)
    }
}

final class HoverView: NSHostingView<IslandView> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

@MainActor final class IslandController: NSObject {
    let model = IslandModel()
    let panel = IslandPanel(
        contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel],
        backing: .buffered, defer: false)
    private var timer: Timer?
    private var hoverTimer: Timer?
    private var outsideSince: TimeInterval?
    private var ignoreUntilExit = false

    func start() {
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.level = .statusBar
        panel.collectionBehavior = [
            .canJoinAllSpaces, .canJoinAllApplications, .fullScreenAuxiliary, .stationary, .ignoresCycle,
        ]
        panel.isFloatingPanel = true
        panel.becomesKeyOnlyIfNeeded = true
        panel.animationBehavior = .none
        panel.setAccessibilityLabel("Astra Island")
        panel.escape = { [weak self] in self?.collapse(escape: true) }
        panel.step = { [weak model] in model?.step($0) }
        let view = HoverView(rootView: IslandView(model: model))
        view.sizingOptions = []
        panel.contentView = view
        model.resize = { [weak self] in self?.layout() }
        model.close = panel.escape
        NotificationCenter.default.addObserver(
            self, selector: #selector(layout),
            name: NSApplication.didChangeScreenParametersNotification, object: nil)
        NSWorkspace.shared.notificationCenter.addObserver(
            self, selector: #selector(layout),
            name: NSWorkspace.didWakeNotification, object: nil)
        NSWorkspace.shared.notificationCenter.addObserver(
            self, selector: #selector(layout),
            name: NSWorkspace.activeSpaceDidChangeNotification, object: nil)
        timer = Timer.scheduledTimer(
            timeInterval: 1, target: self, selector: #selector(tick), userInfo: nil, repeats: true)
        timer?.tolerance = 0.2
        model.refresh()
    }

    @objc private func tick() { model.refresh() }
    // The menu bar can consume mouse-enter events while another app is active.
    @objc private func checkPointer() {
        if panel.frame.contains(NSEvent.mouseLocation) {
            outsideSince = nil
            if !ignoreUntilExit && !model.expanded { model.toggle(true) }
            return
        }
        ignoreUntilExit = false
        guard model.expanded, !panel.isKeyWindow else {
            outsideSince = nil
            return
        }
        let now = ProcessInfo.processInfo.systemUptime
        if let outsideSince {
            if now - outsideSince >= 0.22 { collapse(escape: false) }
        } else {
            outsideSince = now
        }
    }
    private func collapse(escape: Bool) {
        outsideSince = nil
        ignoreUntilExit = escape && panel.frame.contains(NSEvent.mouseLocation)
        panel.makeFirstResponder(nil)
        if panel.isKeyWindow { panel.resignKey() }
        model.toggle(false)
    }
    @objc func layout() {
        guard model.current != nil,
            let screen = NSScreen.screens.first(where: {
                guard let id = $0.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber else {
                    return false
                }
                return CGDisplayIsBuiltin(id.uint32Value) != 0
            })
        else {
            hoverTimer?.invalidate()
            hoverTimer = nil
            outsideSince = nil
            panel.orderOut(nil)
            ignoreUntilExit = false
            return
        }
        let left = screen.auxiliaryTopLeftArea?.maxX ?? screen.frame.midX
        let right = screen.auxiliaryTopRightArea?.minX ?? screen.frame.midX
        let layout = IslandLayout(
            screen: screen.frame, cutout: max(0, right - left), top: screen.safeAreaInsets.top)
        if model.cutout != layout.cutout { model.cutout = layout.cutout }
        if model.bar != layout.bar { model.bar = layout.bar }
        let goal = layout.frame(expanded: model.expanded, asking: model.question != nil)
        if panel.frame != goal {
            let animate =
                panel.isVisible && panel.screen == screen
                && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
            panel.setFrame(goal, display: true, animate: animate)
        }
        if !panel.isVisible { panel.orderFrontRegardless() }
        if hoverTimer == nil {
            let timer = Timer(
                timeInterval: 0.08, target: self, selector: #selector(checkPointer), userInfo: nil, repeats: true)
            timer.tolerance = 0.02
            RunLoop.main.add(timer, forMode: .common)
            hoverTimer = timer
        }
    }
}
