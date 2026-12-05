import AppKit

@MainActor
final class PluginPermissionPrompt: NSPanel {
    private static var pending: PluginPermissionPrompt?
    private var reply: CheckedContinuation<Bool, Never>?
    private var allowed = false

    static func request(title: String, detail: String, parent: NSWindow? = nil, fromMenu: Bool = false) async -> Bool {
        // MenuBarExtra can dismiss its window on mouse-down in an attached sheet,
        // hiding the sheet before its button receives mouse-up.
        if fromMenu { parent?.close() }
        if let pending {
            pending.makeKeyAndOrderFront(nil)
            return false
        }
        let panel = PluginPermissionPrompt(title: title, detail: detail)
        pending = panel
        return await withCheckedContinuation { reply in
            panel.reply = reply
            NSApp.activate()
            if !fromMenu, let parent, parent.isVisible {
                parent.beginSheet(panel) { _ in panel.finishRequest() }
            } else {
                panel.center()
                panel.makeKeyAndOrderFront(nil)
            }
        }
    }

    private init(title: String, detail: String) {
        super.init(contentRect: .zero, styleMask: [.titled, .fullSizeContentView], backing: .buffered, defer: false)
        self.title = L10n.text("插件权限")
        titleVisibility = .hidden
        titlebarAppearsTransparent = true
        isReleasedWhenClosed = false
        hidesOnDeactivate = false

        let heading = NSTextField(wrappingLabelWithString: title)
        heading.font = .systemFont(ofSize: 15, weight: .semibold)
        heading.alignment = .center
        let explanation = NSTextField(wrappingLabelWithString: detail)
        explanation.alignment = .center
        explanation.textColor = .secondaryLabelColor
        let cancel = NSButton(title: L10n.text("取消"), target: self, action: #selector(cancelOperation(_:)))
        cancel.keyEquivalent = "\u{1b}"
        let allow = NSButton(title: L10n.text("允许"), target: self, action: #selector(approve))
        allow.keyEquivalent = "\r"
        let buttons = NSStackView(views: [cancel, allow])
        buttons.spacing = 8
        buttons.distribution = .fillEqually
        let stack = NSStackView(views: [heading, explanation, buttons])
        stack.orientation = .vertical
        stack.alignment = .centerX
        stack.spacing = 6
        stack.setCustomSpacing(20, after: explanation)

        let root = NSView()
        root.addSubview(stack)
        stack.translatesAutoresizingMaskIntoConstraints = false
        let textWidth: CGFloat = 280
        for label in [heading, explanation] {
            label.preferredMaxLayoutWidth = textWidth
            label.widthAnchor.constraint(equalToConstant: textWidth).isActive = true
        }
        NSLayoutConstraint.activate([
            buttons.widthAnchor.constraint(equalTo: stack.widthAnchor),
            stack.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 24),
            stack.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -24),
            stack.topAnchor.constraint(equalTo: root.topAnchor, constant: 24),
            stack.bottomAnchor.constraint(equalTo: root.bottomAnchor, constant: -20)
        ])
        contentView = root
        setContentSize(root.fittingSize)
        defaultButtonCell = allow.cell as? NSButtonCell
    }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        // A menu-bar panel can host a sheet without becoming the application's key window.
        if sheetParent != nil, event.window === self, !event.isARepeat,
           event.modifierFlags.intersection([.shift, .option, .control, .command]).isEmpty {
            switch event.charactersIgnoringModifiers {
            case "\r": approve(); return true
            case "\u{1b}": cancelOperation(nil); return true
            default: break
            }
        }
        return super.performKeyEquivalent(with: event)
    }

    @objc private func approve() {
        allowed = true
        close()
    }

    override func cancelOperation(_ sender: Any?) { close() }

    override func close() {
        if let parent = sheetParent { parent.endSheet(self) }
        super.close()
        finishRequest()
    }

    private func finishRequest() {
        guard Self.pending === self else { return }
        Self.pending = nil
        reply?.resume(returning: allowed)
        reply = nil
    }
}
