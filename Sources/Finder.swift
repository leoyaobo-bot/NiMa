import AppKit
import FinderSync

final class FinderExtension: FIFinderSync {
    private var timer: Timer?

    override init() {
        super.init()
        refreshFolders()
        timer = Timer.scheduledTimer(timeInterval: 2, target: self, selector: #selector(refreshFolders), userInfo: nil, repeats: true)
    }

    @objc private func refreshFolders() {
        let folders = Set((try? Registry.read().folders) ?? [])
        if FIFinderSyncController.default().directoryURLs != folders {
            FIFinderSyncController.default().directoryURLs = folders
        }
    }

    private var runningClient: NSRunningApplication? {
        let appURL = Bundle.main.bundleURL.deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent().resolvingSymlinksInPath()
        return NSRunningApplication.runningApplications(withBundleIdentifier: "dev.niuma.assistant")
            .first { !$0.isTerminated && $0.bundleURL?.resolvingSymlinksInPath() == appURL }
    }

    override func menu(for menuKind: FIMenuKind) -> NSMenu? {
        guard runningClient != nil, menuKind == .contextualMenuForItems,
              let files = FIFinderSyncController.default().selectedItemURLs(), !files.isEmpty else { return nil }
        let menu = NSMenu()
        let root = NSMenuItem(title: "牛马助手", action: nil, keyEquivalent: "")
        let submenu = NSMenu()
        root.submenu = submenu
        menu.addItem(root)
        for match in (try? Registry.read().actions(for: files)) ?? [] {
            add(match.action.title, request: FinderRequest(files: files, plugin: match.plugin.id, action: match.action.id), to: submenu)
        }
        add("在牛马助手中查看", request: FinderRequest(files: files, plugin: nil, action: nil), to: submenu)
        return menu
    }

    private func add(_ title: String, request: FinderRequest, to menu: NSMenu) {
        let item = NSMenuItem(title: title, action: #selector(openRequest(_:)), keyEquivalent: "")
        item.target = self
        item.representedObject = request
        menu.addItem(item)
    }

    @objc private func openRequest(_ item: NSMenuItem) {
        guard let app = runningClient?.bundleURL,
              let request = item.representedObject as? FinderRequest,
              let data = try? JSONEncoder().encode(request) else { return }
        var components = URLComponents()
        components.scheme = "niuma-assistant"
        components.host = "finder"
        components.queryItems = [URLQueryItem(name: "request", value: data.base64EncodedString())]
        guard let url = components.url else { return }
        NSWorkspace.shared.open([url], withApplicationAt: app, configuration: NSWorkspace.OpenConfiguration()) { _, _ in }
    }
}
