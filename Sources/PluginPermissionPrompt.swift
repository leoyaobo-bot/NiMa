import AppKit

@MainActor
final class PluginPermissionPrompt: NSPanel {
    private static var pending: PluginPermissionPrompt?
    private var reply: CheckedContinuation<Bool, Never>?
    private var allowed = false

    static func request(title: String, detail: String) async -> Bool {
        if let pending {
            pending.makeKeyAndOrderFront(nil)
            return false
        }
        let panel = PluginPermissionPrompt(title: title, detail: detail)
        pending = panel
        return await withCheckedContinuation { reply in
            panel.reply = reply
            panel.center()
            NSApp.activate()
            panel.makeKeyAndOrderFront(nil)
        }
    }

    private init(title: String, detail: String) {
        super.init(contentRect: .zero, styleMask: [.titled], backing: .buffered, defer: false)
        self.title = L10n.text("插件权限")
        isReleasedWhenClosed = false
        hidesOnDeactivate = false

        let heading = NSTextField(wrappingLabelWithString: title)
        heading.font = .boldSystemFont(ofSize: NSFont.systemFontSize)
        let explanation = NSTextField(wrappingLabelWithString: detail)
        explanation.textColor = .secondaryLabelColor
        let cancel = NSButton(title: L10n.text("取消"), target: self, action: #selector(cancelOperation(_:)))
        cancel.keyEquivalent = "\u{1b}"
        let allow = NSButton(title: L10n.text("允许"), target: self, action: #selector(approve))
        allow.keyEquivalent = "\r"
        let buttons = NSStackView(views: [cancel, allow])
        buttons.spacing = 8

        let content = NSStackView(views: [heading, explanation, buttons])
        content.orientation = .vertical
        content.alignment = .trailing
        content.spacing = 8
        content.setCustomSpacing(18, after: explanation)
        content.edgeInsets = NSEdgeInsets(top: 20, left: 20, bottom: 20, right: 20)
        for label in [heading, explanation] {
            label.preferredMaxLayoutWidth = 320
            label.widthAnchor.constraint(equalToConstant: 320).isActive = true
        }
        contentView = content
        setContentSize(content.fittingSize)
        defaultButtonCell = allow.cell as? NSButtonCell
    }

    @objc private func approve() {
        allowed = true
        close()
    }

    override func cancelOperation(_ sender: Any?) { close() }

    override func close() {
        super.close()
        Self.pending = nil
        reply?.resume(returning: allowed)
        reply = nil
    }
}
