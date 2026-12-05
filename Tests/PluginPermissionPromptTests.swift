import AppKit

@main
struct PluginPermissionPromptTests {
    @MainActor
    static func main() {
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        app.finishLaunching()
        Task { @MainActor in
            let parent = NSPanel(contentRect: NSRect(x: 100, y: 100, width: 248, height: 180),
                                 styleMask: [.titled], backing: .buffered, defer: false)
            parent.isReleasedWhenClosed = false
            for source in ["standalone", "sheet", "menu"] {
                let attached = source == "sheet"
                let menu = source == "menu"
                for (key, expected) in [(false, true), (false, false), (true, true), (true, false)] {
                    if attached || menu { parent.makeKeyAndOrderFront(nil) }
                    Task { @MainActor in
                        try? await Task.sleep(for: .milliseconds(120))
                        guard let window = app.windows.first(where: { $0 is PluginPermissionPrompt && $0.isVisible }),
                              let view = window.contentView else { fatalError("Missing permission panel") }
                        precondition(window.titleVisibility == .hidden, "Duplicate permission title bar")
                        let views = descendants(view)
                        precondition(!views.contains(where: { $0 is NSImageView }))
                        let label = L10n.text(expected ? "允许" : "取消")
                        guard let button = views.compactMap({ $0 as? NSButton }).first(where: { $0.title == label }) else {
                            fatalError("Missing button")
                        }
                        if menu {
                            // Clicking outside a transient MenuBarExtra can dismiss it before mouse-up.
                            parent.orderOut(nil)
                            guard window.isVisible && window.sheetParent == nil else {
                                fputs("FAIL: menu dismissal hid a pending permission request\n", stderr)
                                exit(1)
                            }
                        }
                        precondition((window.sheetParent != nil) == attached)
                        let rect = button.convert(button.bounds, to: view)
                        precondition(rect.minX >= 18 && view.bounds.maxX - rect.maxX >= 18, "Button touches panel edge")
                        if key {
                            let character = expected ? "\r" : "\u{1b}"
                            let event = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [],
                                timestamp: 0, windowNumber: window.windowNumber, context: nil, characters: character,
                                charactersIgnoringModifiers: character, isARepeat: false, keyCode: expected ? 36 : 53)!
                            app.postEvent(event, atStart: false)
                        } else {
                            let center = button.convert(NSPoint(x: button.bounds.midX, y: button.bounds.midY), to: nil)
                            for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
                                let event = NSEvent.mouseEvent(with: type, location: center, modifierFlags: [], timestamp: 0,
                                    windowNumber: window.windowNumber, context: nil, eventNumber: 1, clickCount: 1, pressure: 1)!
                                app.postEvent(event, atStart: false)
                            }
                        }
                    }
                    let result = await PluginPermissionPrompt.request(title: "允许“禁止休眠”让 Mac 保持唤醒吗？", detail: "打开开关时，Mac 会保持唤醒和亮屏。关闭后恢复系统休眠设置。", parent: attached || menu ? parent : nil, fromMenu: menu)
                    precondition(result == expected)
                    if menu {
                        for _ in 0..<3 {
                            parent.makeKeyAndOrderFront(nil)
                            try? await Task.sleep(for: .milliseconds(50))
                            precondition(parent.attachedSheet == nil && !app.windows.contains { $0 is PluginPermissionPrompt && $0.isVisible })
                            parent.orderOut(nil)
                        }
                    }
                    print("PASS", source, key ? "keyboard" : "mouse", expected ? "allow" : "cancel")
                }
            }
            exit(0)
        }
        DispatchQueue.global().asyncAfter(deadline: .now() + 10) { fatalError("Unresponsive permission panel") }
        app.run()
    }

    @MainActor private static func descendants(_ view: NSView) -> [NSView] {
        [view] + view.subviews.flatMap(descendants)
    }
}
