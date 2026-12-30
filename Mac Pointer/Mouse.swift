import AppKit
import ApplicationServices

final class Mouse {
    private var dragging = false
    private var lastClick = Date.distantPast
    private var lastClickPoint = CGPoint.zero
    private var clickCount: Int64 = 1

    init() {
        // Prompts for Accessibility permission on first launch
        let key = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
        _ = AXIsProcessTrustedWithOptions([key: true] as CFDictionary)
    }

    private var position: CGPoint { CGEvent(source: nil)?.location ?? .zero }

    func handle(command: UInt8, x: Int, y: Int) {
        switch command {
        case 0: move(dx: CGFloat(x), dy: CGFloat(y))
        case 1: leftClick()
        case 2:
            post(.rightMouseDown, at: position, button: .right)
            post(.rightMouseUp, at: position, button: .right)
        case 3:
            CGEvent(scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 1,
                    wheel1: Int32(y), wheel2: 0, wheel3: 0)?.post(tap: .cghidEventTap)
        case 4:
            dragging = true
            post(.leftMouseDown, at: position)
        case 5: release()
        case 7: pressShortcut(keyCode: 49, flags: .maskCommand)     // Spotlight: Command+Space
        case 8: openMissionControl()                                // Mission Control
        case 9: pressMediaKey(16)                                   // Play/Pause: NX_KEYTYPE_PLAY
        case 11: pressShortcut(keyCode: 36, flags: [])              // Return
        case 12: pressShortcut(keyCode: 51, flags: [])              // Delete
        case 13: pressShortcut(keyCode: 53, flags: [])              // Escape
        case 14: pressShortcut(keyCode: 8, flags: .maskCommand)      // Copy
        case 15: pressShortcut(keyCode: 9, flags: .maskCommand)      // Paste
        case 16: pressShortcut(keyCode: 123, flags: [])              // Left arrow
        case 17: pressShortcut(keyCode: 124, flags: [])              // Right arrow
        default: break
        }
    }

    private func openMissionControl() {
        let url = URL(fileURLWithPath: "/System/Applications/Mission Control.app")
        NSWorkspace.shared.open(url)
    }

    func pasteText(_ text: String) {
        let pasteboard = NSPasteboard.general
        let savedItems: [[(NSPasteboard.PasteboardType, Data)]] = (pasteboard.pasteboardItems ?? []).map { item in
            item.types.compactMap { type in
                item.data(forType: type).map { (type, $0) }
            }
        }

        pasteboard.clearContents()
        guard pasteboard.setString(text, forType: .string) else { return }
        let writtenChangeCount = pasteboard.changeCount

        pressShortcut(keyCode: 9, flags: .maskCommand) // Paste: Command+V

        // Restore the previous clipboard after the target app reads the paste
        if !savedItems.isEmpty {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
                guard pasteboard.changeCount == writtenChangeCount else { return }
                pasteboard.clearContents()
                let items = savedItems.map { entries -> NSPasteboardItem in
                    let item = NSPasteboardItem()
                    for (type, data) in entries {
                        item.setData(data, forType: type)
                    }
                    return item
                }
                pasteboard.writeObjects(items)
            }
        }
    }

    private func pressShortcut(keyCode: CGKeyCode, flags: CGEventFlags) {
        // Use an isolated event source so modifier flags never latch onto subsequent mouse clicks
        let source = CGEventSource(stateID: .privateState)
        let keyDown = CGEvent(keyboardEventSource: source, virtualKey: keyCode, keyDown: true)
        keyDown?.flags = flags
        keyDown?.post(tap: .cghidEventTap)

        DispatchQueue.main.asyncAfter(deadline: .now() + 0.025) {
            let keyUp = CGEvent(keyboardEventSource: source, virtualKey: keyCode, keyDown: false)
            keyUp?.flags = []
            keyUp?.post(tap: .cghidEventTap)
        }
    }

    private func pressMediaKey(_ key: Int32) {
        func post(down: Bool) {
            let state: Int32 = down ? 0xa00 : 0xb00
            let flags = NSEvent.ModifierFlags(rawValue: UInt(state))
            let data1 = Int((key << 16) | state)
            let event = NSEvent.otherEvent(
                with: .systemDefined,
                location: .zero,
                modifierFlags: flags,
                timestamp: 0,
                windowNumber: 0,
                context: nil,
                subtype: 8,
                data1: data1,
                data2: -1
            )
            event?.cgEvent?.post(tap: .cghidEventTap)
        }
        post(down: true)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.025) {
            post(down: false)
        }
    }

    func release() {
        guard dragging else { return }
        dragging = false
        post(.leftMouseUp, at: position)
    }

    private func move(dx: CGFloat, dy: CGFloat) {
        let now = position
        var target = CGPoint(x: now.x + dx, y: now.y + dy)
        var display = CGDirectDisplayID()
        var count: UInt32 = 0
        CGGetDisplaysWithPoint(target, 1, &display, &count)
        if count == 0 { // off every screen: stop at the current screen's edge
            CGGetDisplaysWithPoint(now, 1, &display, &count)
            let r = count > 0 ? CGDisplayBounds(display) : CGDisplayBounds(CGMainDisplayID())
            target.x = min(max(target.x, r.minX), r.maxX - 1)
            target.y = min(max(target.y, r.minY), r.maxY - 1)
        }
        post(dragging ? .leftMouseDragged : .mouseMoved, at: target)
    }

    private func leftClick() {
        let point = position
        let quick = Date().timeIntervalSince(lastClick) < NSEvent.doubleClickInterval
        let near = hypot(point.x - lastClickPoint.x, point.y - lastClickPoint.y) < 6
        clickCount = quick && near ? clickCount + 1 : 1
        lastClick = Date()
        lastClickPoint = point
        dragging = false
        post(.leftMouseDown, at: point, clicks: clickCount)
        post(.leftMouseUp, at: point, clicks: clickCount)
    }

    private func post(_ type: CGEventType, at point: CGPoint,
                      button: CGMouseButton = .left, clicks: Int64 = 1) {
        let event = CGEvent(mouseEventSource: nil, mouseType: type,
                            mouseCursorPosition: point, mouseButton: button)
        event?.setIntegerValueField(.mouseEventClickState, value: clicks)
        event?.post(tap: .cghidEventTap)
    }
}
