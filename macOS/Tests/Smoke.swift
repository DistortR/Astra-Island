import AppKit
import SwiftUI

@main enum Smoke {
    @MainActor static func main() {
        let app = NSApplication.shared
        app.finishLaunching()
        app.setActivationPolicy(.accessory)
        let controller = IslandController()
        if #available(macOS 26, *) {
            assert(IslandView.usesGlass != NSWorkspace.shared.accessibilityDisplayShouldReduceTransparency)
        }
        controller.start()
        guard
            let screen = NSScreen.screens.first(where: {
                CGDisplayIsBuiltin(
                    CGDirectDisplayID(
                        ($0.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as! NSNumber).uint32Value))
                    != 0
            })
        else { fatalError("No internal screen") }
        let original = CGEvent(source: nil)!.location
        let top = NSScreen.screens[0].frame.maxY - screen.frame.maxY
        func hover(_ offset: CGFloat, _ depth: CGFloat) {
            let point = CGPoint(x: screen.frame.midX + offset, y: top + depth)
            precondition(CGWarpMouseCursorPosition(point) == .success)
            wait(0.75)
        }
        let m = controller.model
        for index in 0..<5 {
            m.preview(index)
            for open in [false, true] {
                if open {
                    let x = index == 0 ? 0 : (m.cutout / 2 + 36) * (index.isMultiple(of: 2) ? -1 : 1)
                    hover(x, m.bar / 2)
                    assert(m.expanded, "Hover did not open the panel")
                    hover(0, 100)
                } else {
                    hover(320, 280)
                }
                assert(m.expanded == open)
                let window = controller.panel
                assert(window.isVisible && window.screen == screen)
                if index == 0 {
                    FileHandle.standardError.write(
                        Data("screen \(screen.frame), panel \(window.frame), cutout \(m.cutout)\n".utf8))
                }
                if !open { assert(window.frame.minY == screen.frame.maxY - screen.safeAreaInsets.top) }
                assert(abs(window.frame.maxY - screen.frame.maxY) < 1)
                assert(abs(window.frame.midX - screen.frame.midX) < 1)
                assert(!window.isKeyWindow)
                if CommandLine.arguments.contains("--capture") && (index == 0 || (index == 1 && open)) {
                    let capture = Process()
                    capture.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
                    capture.arguments = [
                        "-x", "-o", "-l", String(window.windowNumber),
                        open ? ".build/glass-\(index).png" : ".build/compact.png",
                    ]
                    try! capture.run()
                    capture.waitUntilExit()
                }
                let view = window.contentView!
                view.layoutSubtreeIfNeeded()
                let bitmap = view.bitmapImageRepForCachingDisplay(in: view.bounds)!
                view.cacheDisplay(in: view.bounds, to: bitmap)
                let data = bitmap.representation(using: .png, properties: [:])!
                try! data.write(to: URL(fileURLWithPath: ".build/state-\(index)-\(open).png"))
            }
        }
        m.preview(0)
        hover(0, m.bar / 2)
        let panel = controller.panel
        func wait(_ seconds: Double) {
            let end = Date().addingTimeInterval(seconds)
            while Date() < end {
                if let event = app.nextEvent(matching: .any, until: end, inMode: .default, dequeue: true) {
                    app.sendEvent(event)
                }
                app.updateWindows()
            }
        }
        wait(0.4)
        let point = NSPoint(x: 80, y: 48)
        for type in [NSEvent.EventType.leftMouseUp, .leftMouseDown] {
            let event = NSEvent.mouseEvent(
                with: type, location: point, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                windowNumber: panel.windowNumber, context: nil, eventNumber: 1, clickCount: 1, pressure: 1)!
            if type == .leftMouseUp { app.postEvent(event, atStart: true) } else { panel.sendEvent(event) }
        }
        wait(0.25)
        guard let editor = panel.firstResponder as? NSTextView else { fatalError("Composer did not focus") }
        editor.insertText("Test draft", replacementRange: NSRange(location: NSNotFound, length: 0))
        wait(0.1)
        assert(m.draft == "Test draft")
        panel.sendEvent(
            NSEvent.keyEvent(
                with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: panel.windowNumber,
                context: nil, characters: "\u{1b}", charactersIgnoringModifiers: "\u{1b}", isARepeat: false,
                keyCode: 53)!)
        wait(0.3)
        assert(!m.expanded && !panel.isKeyWindow)
        CGWarpMouseCursorPosition(original)
        print("PASS • camera, both wings, panel body, pointer exit, click to type and Escape")
        if CommandLine.arguments.contains("--fullscreen") {
            let sample = NSWindow(
                contentRect: NSRect(x: 0, y: 0, width: 700, height: 480),
                styleMask: [.titled, .resizable, .closable], backing: .buffered, defer: false, screen: screen)
            sample.title = "Astra fullscreen test"
            sample.collectionBehavior = .fullScreenPrimary
            sample.isReleasedWhenClosed = false
            sample.center()
            sample.makeKeyAndOrderFront(nil)
            app.activate()
            wait(0.5)
            sample.toggleFullScreen(nil)
            wait(2)
            let entered = sample.styleMask.contains(.fullScreen)
            let windows = (CGWindowListCopyWindowInfo(.optionOnScreenOnly, kCGNullWindowID) as? [JSON] ?? [])
            let ids = windows.compactMap { $0["kCGWindowNumber"] as? Int }
            let front = ids.firstIndex(of: panel.windowNumber) ?? Int.max
            let behind = ids.firstIndex(of: sample.windowNumber) ?? 0
            let visible = panel.isOnActiveSpace && front < behind && panel.screen == screen
            FileHandle.standardError.write(Data("Astra at \(front) test app \(behind)\n".utf8))
            FileHandle.standardError.write(
                Data(
                    "entered \(entered) active \(panel.isOnActiveSpace) visible \(panel.occlusionState.contains(.visible)) frame \(panel.frame) sample \(sample.frame)\n"
                        .utf8))
            if entered {
                sample.toggleFullScreen(nil)
                wait(2)
            }
            sample.close()
            precondition(entered && visible, "Check fullscreen visibility")
            print("PASS • panel visible in a native fullscreen Space")
        }
        m.live(paused: true)
        assert(!controller.panel.isVisible)
        print("PASS • 5 compact and expanded states, internal screen alignment, hover preserved focus, pause")
    }
}
