import AppKit

@main
struct PluginPermissionPromptTests {
    @MainActor
    static func main() {
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        app.finishLaunching()
        Task { @MainActor in
            for (key, expected) in [(false, true), (false, false), (true, true), (true, false)] {
                Task { @MainActor in
                    try? await Task.sleep(for: .milliseconds(120))
                    guard let window = app.windows.first(where: { $0 is PluginPermissionPrompt && $0.isVisible }),
                          let view = window.contentView else { fatalError("Missing permission panel") }
                    let views = descendants(view)
                    precondition(!views.contains(where: { $0 is NSImageView }))
                    let label = L10n.text(expected ? "允许" : "取消")
                    guard let button = views.compactMap({ $0 as? NSButton }).first(where: { $0.title == label }) else {
                        fatalError("Missing button")
                    }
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
                let result = await PluginPermissionPrompt.request(title: "Test", detail: "Test access")
                precondition(result == expected)
                print("PASS", key ? "keyboard" : "mouse", expected ? "allow" : "cancel")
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
