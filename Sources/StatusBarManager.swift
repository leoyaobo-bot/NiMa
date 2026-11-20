import AppKit
import ApplicationServices
import Observation

enum StatusBarTray {
    static let tile: CGFloat = 34
    static let gap: CGFloat = 4
    static let systemInputMenuID = "controlcenter-textInput-id"

    static func isOnline(drawn: Bool?, shown: Bool, collected: Bool, running: Bool, seen: Bool) -> Bool {
        if drawn == true { return true }
        if collected && !shown { return running && seen }
        return drawn == nil && running && shown && seen
    }

    static func belongsToApplication(_ bundleURL: URL, root: URL, independentRoots: [URL] = []) -> Bool {
        let rootPath = root.standardizedFileURL.path
        let bundlePath = bundleURL.standardizedFileURL.path
        if bundlePath == rootPath { return true }
        guard bundlePath.hasPrefix(rootPath + "/Contents/") else { return false }
        return !independentRoots.contains { independentRoot in
            let path = independentRoot.standardizedFileURL.path
            return path.hasPrefix(rootPath + "/Contents/") &&
                (bundlePath == path || bundlePath.hasPrefix(path + "/Contents/"))
        }
    }

    static func matchesApplication(_ title: String, runningName: String?, bundleURL: URL?) -> Bool {
        title == runningName || title == bundleURL?.deletingPathExtension().lastPathComponent
    }

    static func displayName(_ title: String, bundleIdentifier: String?) -> String {
        bundleIdentifier == "com.openai.codex" && title == "ChatGPT" ? "Codex (ChatGPT)" : title
    }

    static func isRendered(_ frame: CGRect, displays: [CGRect]) -> Bool {
        guard frame.width > 0, frame.height > 0, !frame.isInfinite else { return false }
        return displays.isEmpty || displays.contains { $0.contains(CGPoint(x: frame.midX, y: frame.midY)) }
    }
}

struct StatusBarToggleFeedback {
    enum State {
        case visible, hiding, hidden, restoring
    }

    let id: String
    let collecting: Bool

    static func state(for id: String, collected: Bool, pending: Self?) -> State {
        if let pending, pending.id == id { return pending.collecting ? .hiding : .restoring }
        return collected ? .hidden : .visible
    }
}

struct StatusBarEntry: Equatable {
    let owner: pid_t
    let frame: CGRect
}

struct StatusBarHideObservation {
    let owners: Set<pid_t>
    private var previous: [[StatusBarEntry]]?

    init(owners: Set<pid_t>) {
        self.owners = owners
    }

    mutating func record(_ bars: [[StatusBarEntry]]?) -> Bool? {
        guard !owners.isEmpty, let bars, !bars.isEmpty,
              bars.allSatisfy({ !$0.isEmpty && $0.allSatisfy {
                  StatusBarTray.isRendered($0.frame, displays: [])
              } }) else {
            previous = nil
            return nil
        }
        let settled = previous == bars
        previous = bars
        if bars.joined().contains(where: { owners.contains($0.owner) }) { return true }
        return settled ? false : nil
    }
}

enum StatusBarControlValue {
    static func priority(role: String) -> Int {
        switch role {
        case "AXSwitch", kAXCheckBoxRole: return 2
        case kAXButtonRole: return 1
        default: return 0
        }
    }

    static func title(_ attributes: [String?]) -> String? {
        attributes.compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines) }
            .first { !$0.isEmpty }
    }

    static func visibility(_ raw: Any?) -> Bool? {
        if let number = raw as? NSNumber {
            switch number.doubleValue {
            case 0: return false
            case 1: return true
            default: return nil
            }
        }
        switch (raw as? String)?.lowercased() {
        case "0", "off": return false
        case "1", "on": return true
        default: return nil
        }
    }
}

@MainActor
enum StatusBarPermission {
    static func recheck(retries: Int, interval: Duration, check: () -> Bool) async -> Bool {
        if check() { return true }
        for _ in 0..<retries {
            do { try await Task.sleep(for: interval) } catch { return false }
            if check() { return true }
        }
        return false
    }
}

enum StatusBarRefreshSource {
    case launch, panel, permissionGranted

    var mayOpenSettings: Bool { self != .panel }

    static func afterPermissionCheck(wasTrusted: Bool, trusted: Bool) -> Self? {
        guard trusted else { return nil }
        return wasTrusted ? .panel : .permissionGranted
    }
}

enum StatusBarSettingsOpen {
    static func configuration(hasVisibleWindow: Bool) -> NSWorkspace.OpenConfiguration {
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.activates = false
        configuration.hides = !hasVisibleWindow
        configuration.promptsUserIfNeeded = false
        return configuration
    }
}

@Observable
final class StatusBarPreferences {
    private let defaults: UserDefaults
    private let collectionKey = "CollectedStatusBarItems"
    private let restorationKey = "StatusBarRestorationPending"
    private(set) var collected: Set<String>
    private(set) var restorationPending: Set<String>

    init(defaults: UserDefaults) {
        self.defaults = defaults
        let saved = Set(defaults.stringArray(forKey: collectionKey) ?? [])
        collected = saved
        // Older builds kept collected items hidden when they quit.
        restorationPending = defaults.stringArray(forKey: restorationKey).map(Set.init) ?? saved
    }

    func recordCollection(_ id: String, enabled: Bool) {
        if enabled { collected.insert(id) } else { collected.remove(id) }
        defaults.set(collected.sorted(), forKey: collectionKey)
    }

    func prepareToHide(_ id: String) {
        restorationPending.insert(id)
        defaults.set(restorationPending.sorted(), forKey: restorationKey)
    }

    func recordRestored(_ id: String) {
        restorationPending.remove(id)
        defaults.set(restorationPending.sorted(), forKey: restorationKey)
    }
}

@MainActor
@Observable
final class StatusBarManager {
    struct Item: Identifiable, Sendable {
        let id: String
        let title: String
        let symbol: String
        var app: NSRunningApplication?
        var settingsBundleID: String?
        var shown: Bool
        var online = false
        var drawn: Bool?
        var glyph: Data?
        var fallbackIcon: NSImage?

        var isThirdParty: Bool { id.hasPrefix("app:") }
        var isSystemInputMenu: Bool { id == StatusBarTray.systemInputMenuID }
        var usesNativeGlyph: Bool { !isSystemInputMenu }
        var displayTitle: String {
            if isSystemInputMenu { return L10n.text("系统输入法菜单") }
            if id == "app:SogouInput" || app?.bundleIdentifier == "com.sogou.inputmethod.sogou" {
                return L10n.text("搜狗输入法")
            }
            return StatusBarTray.displayName(title, bundleIdentifier: app?.bundleIdentifier ?? settingsBundleID)
        }
        var isComputerUseHelper: Bool {
            app?.bundleIdentifier == "com.openai.sky.CUAService" || id == "app:Codex Computer Use"
        }
    }

    private let access = StatusBarAccess()
    private let preferences = StatusBarPreferences(defaults: .standard)
    private(set) var items: [Item] = []
    private(set) var trusted = AXIsProcessTrusted()
    private(set) var busy = false
    private(set) var message: String?
    private var pendingToggle: StatusBarToggleFeedback?
    private var endingSession = false
    private var requestedPermission = false
    @ObservationIgnored private var permissionTask: Task<Void, Never>?
    private var lastScan: ContinuousClock.Instant?

    var collected: Set<String> { preferences.collected }

    func toggleFeedback(for id: String) -> StatusBarToggleFeedback.State {
        StatusBarToggleFeedback.state(for: id, collected: collected.contains(id), pending: pendingToggle)
    }

    private func refreshPresence() async {
        guard trusted, !busy, !endingSession, !items.isEmpty else { return }
        let before = items
        let selection = collected
        let updated = await access.presence(for: before, collected: selection)
        guard !busy, !endingSession, collected == selection,
              items.map(\.id) == before.map(\.id), items.map(\.shown) == before.map(\.shown) else { return }
        if zip(items, updated).contains(where: {
            $0.online != $1.online || $0.drawn != $1.drawn || $0.glyph != $1.glyph || $0.fallbackIcon !== $1.fallbackIcon
                || $0.app?.processIdentifier != $1.app?.processIdentifier
        }) {
            items = updated
        }
    }

    func startSession() async {
        trusted = AXIsProcessTrusted()
        await refreshControls(from: .launch)
    }

    func refreshPanel(scanControls: Bool = false) async {
        guard !busy, !endingSession else { return }
        let wasTrusted = trusted
        trusted = AXIsProcessTrusted()
        guard let source = StatusBarRefreshSource.afterPermissionCheck(wasTrusted: wasTrusted, trusted: trusted) else {
            lastScan = nil
            return
        }
        if source == .permissionGranted {
            lastScan = nil
            await refreshControls(from: source)
            return
        }
        if (scanControls || items.isEmpty), await refreshControls(from: .panel) { return }
        await refreshPresence()
    }

    func requestPermission() {
        if requestedPermission {
            if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
                NSWorkspace.shared.open(url)
            }
        } else {
            requestedPermission = true
            let prompt = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
            _ = AXIsProcessTrustedWithOptions([prompt: true] as CFDictionary)
        }
        message = nil
        permissionTask?.cancel()
        permissionTask = Task { [weak self] in
            let granted = await StatusBarPermission.recheck(retries: 120, interval: .milliseconds(500),
                                                            check: AXIsProcessTrusted)
            guard let self, !Task.isCancelled, !self.endingSession else { return }
            if granted {
                await self.refreshPanel()
            } else if !self.trusted {
                self.message = L10n.text("macOS 尚未认可当前副本。若快乐马已开启，请移除旧条目，用「+」添加当前副本，再退出并重新打开。")
            }
        }
    }

    @discardableResult
    private func refreshControls(from source: StatusBarRefreshSource) async -> Bool {
        guard trusted, !busy, !endingSession, !Task.isCancelled else { return false }
        if source == .panel, let lastScan, ContinuousClock.now - lastScan < .seconds(3) { return false }
        busy = true
        defer { busy = false }
        if source == .permissionGranted {
            // Reserve the scan before starting work that must survive the menu closing.
            return await Task { await loadControls(from: source) }.value
        }
        return await loadControls(from: source)
    }

    private func loadControls(from source: StatusBarRefreshSource) async -> Bool {
        let current = await access.scan(openSettings: source.mayOpenSettings)
        guard !Task.isCancelled, !endingSession else { return false }
        lastScan = .now
        guard !current.isEmpty else {
            if items.isEmpty && source.mayOpenSettings {
                message = L10n.text("暂时无法读取菜单栏图标。请在系统设置中打开「菜单栏」，再打开快乐马。")
            }
            return false
        }
        // Show the discovered list before applying the saved configuration.
        message = nil
        items = await access.presence(for: current, collected: collected)
        guard source != .panel else { return true }
        for item in items {
            if collected.contains(item.id), item.shown || item.drawn == true {
                _ = await hide(item)
            } else if !collected.contains(item.id), preferences.restorationPending.contains(item.id),
                      await access.setShown(true, id: item.id) {
                preferences.recordRestored(item.id)
                updateShown(true, id: item.id)
            }
        }
        return true
    }

    func restoreForQuit() async -> Int {
        endingSession = true
        permissionTask?.cancel()
        while busy { try? await Task.sleep(for: .milliseconds(50)) }
        guard !preferences.restorationPending.isEmpty else { return 0 }
        trusted = AXIsProcessTrusted()
        guard trusted else { return preferences.restorationPending.count }
        for id in preferences.restorationPending.sorted() {
            if await access.setShown(true, id: id) {
                preferences.recordRestored(id)
                updateShown(true, id: id)
            }
        }
        return preferences.restorationPending.count
    }

    func resumeAfterCancelledQuit() async {
        endingSession = false
        lastScan = nil
        await startSession()
    }

    func toggleCollected(for item: Item) async {
        guard !busy, !endingSession, trusted,
              let current = items.first(where: { $0.id == item.id }) else { return }
        let enabled = !collected.contains(current.id)
        busy = true
        pendingToggle = StatusBarToggleFeedback(id: current.id, collecting: enabled)
        defer {
            pendingToggle = nil
            busy = false
        }
        message = nil

        let updated: Bool
        if enabled {
            updated = current.shown || current.drawn == true ? await hide(current) : true
        } else if !preferences.restorationPending.contains(current.id) && !current.online {
            // Cancel a preset without changing an unrelated system setting.
            updated = true
        } else {
            updated = await access.setShown(true, id: current.id)
            if updated {
                preferences.recordRestored(current.id)
                updateShown(true, id: current.id)
            }
        }
        guard updated else {
            if message == nil {
                message = L10n.text("系统未更新「%@」的显示状态。", current.displayTitle)
            }
            return
        }
        preferences.recordCollection(current.id, enabled: enabled)
    }

    private func updateShown(_ shown: Bool, id: String) {
        if let index = items.firstIndex(where: { $0.id == id }) {
            items[index].shown = shown
        }
    }

    private func hide(_ item: Item) async -> Bool {
        let wasPending = preferences.restorationPending.contains(item.id)
        if item.shown && !wasPending { preferences.prepareToHide(item.id) }
        guard await access.setShown(false, id: item.id) else {
            message = L10n.text("无法确认「%@」的系统菜单栏开关已关闭。", item.displayTitle)
            return false
        }
        if item.isThirdParty, item.drawn == true {
            let drawn = await access.drawnAfterHiding(item)
            if drawn != false {
                if item.shown, await access.setShown(true, id: item.id), !wasPending {
                    preferences.recordRestored(item.id)
                }
                message = drawn == true
                    ? L10n.text("关闭系统开关后，「%@」的图标仍在菜单栏。", item.displayTitle)
                    : L10n.text("暂时无法确认「%@」的图标已收起。", item.displayTitle)
                return false
            }
        }
        if let index = items.firstIndex(where: { $0.id == item.id }) {
            items[index].shown = false
            if item.isThirdParty && item.drawn == true { items[index].drawn = false }
        }
        return true
    }
}

private actor StatusBarAccess {
    typealias Item = StatusBarManager.Item

    private struct Control {
        let item: Item
        let element: AXUIElement
        var priority = 0
    }

    private let settingsID = "com.apple.systempreferences"
    private var cachedControls: [String: Control] = [:]

    func scan(openSettings: Bool) async -> [Item] {
        var current = controls()
        if current.isEmpty && openSettings,
           let url = URL(string: "x-apple.systempreferences:com.apple.ControlCenter-Settings.extension") {
            let configuration = StatusBarSettingsOpen.configuration(hasVisibleWindow: settingsHasVisibleWindow())
            guard let settings = try? await NSWorkspace.shared.open(url, configuration: configuration) else { return [] }
            if configuration.hides, settings.bundleIdentifier == settingsID, !settings.isHidden {
                // A deep link can show a window even for a running, hidden instance.
                _ = settings.hide()
            }
            // Poll for the page itself, then perform a single full discovery.
            for _ in 0..<16 {
                if let window = settingsWindow(), menuBarPageReady(window) {
                    current = controls(in: window)
                    if !current.isEmpty { break }
                }
                do { try await Task.sleep(for: .milliseconds(100)) } catch { return [] }
            }
        }
        if !current.isEmpty {
            cachedControls = Dictionary(uniqueKeysWithValues: current.map { ($0.item.id, $0) })
        }
        return current.map(\.item)
    }

    func setShown(_ shown: Bool, id: String) async -> Bool {
        if let control = cachedControls[id], value(control.element) != nil {
            return await setShown(shown, control: control)
        }
        let items = await scan(openSettings: true)
        guard items.contains(where: { $0.id == id }), let control = cachedControls[id] else { return false }
        return await setShown(shown, control: control)
    }

    private func settingsHasVisibleWindow() -> Bool {
        guard let settings = settingsApplication(), !settings.isHidden else { return false }
        if settings.isActive { return true }
        guard let window = settingsWindow() else { return false }
        let minimized: Bool? = attribute(window, kAXMinimizedAttribute)
        return minimized != true
    }

    private func settingsApplication() -> NSRunningApplication? {
        NSRunningApplication.runningApplications(withBundleIdentifier: settingsID).first
    }

    private func settingsWindow() -> AXUIElement? {
        guard let settings = settingsApplication() else { return nil }
        let application = AXUIElementCreateApplication(settings.processIdentifier)
        AXUIElementSetMessagingTimeout(application, 0.2)
        return attribute(application, kAXMainWindowAttribute) ??
               (attribute(application, kAXWindowsAttribute) as [AXUIElement]?)?.first
    }

    private func menuBarPageReady(_ window: AXUIElement) -> Bool {
        let title: String? = attribute(window, kAXTitleAttribute)
        return title == "Menu Bar" || title == "菜单栏" || title == "選單列"
    }

    private func controls() -> [Control] {
        guard let window = settingsWindow() else { return [] }
        return controls(in: window)
    }

    private struct SettingsNode {
        let element: AXUIElement
        let role: String
        let identifier: String
        let title: String?
        let value: Any?
    }

    private func controls(in window: AXUIElement) -> [Control] {
        let all = settingsNodes(window, depth: 12)
        let system: [(String, String, String)] = [
            ("controlcenter-wifi-id", "Wi-Fi", "wifi"),
            ("controlcenter-battery-id", "电池", "battery.100"),
            (StatusBarTray.systemInputMenuID, "输入法", "keyboard")
        ]
        var found = system.compactMap { id, title, symbol -> Control? in
            guard let node = all.first(where: { $0.identifier == id && StatusBarControlValue.visibility($0.value) != nil }),
                  let shown = StatusBarControlValue.visibility(node.value) else { return nil }
            return Control(item: Item(id: id, title: L10n.text(title), symbol: symbol, shown: shown), element: node.element)
        }

        let headings = ["Allow in the Menu Bar", "允许在菜单栏显示", "允許在選單列中顯示"]
        let heading = all.firstIndex { node in
            let first = node.title ?? ""
            let second = node.value as? String ?? ""
            return headings.contains(first) || headings.contains(second)
        }
        guard let boundary = heading ?? all.lastIndex(where: {
            $0.identifier == StatusBarTray.systemInputMenuID
        }) else { return found }

        let running = NSWorkspace.shared.runningApplications.filter { !$0.isTerminated }
        let ownNames = ["快乐马", "牛马助手", "Happy Horse", "NiuMa"]
        let entries = all.dropFirst(boundary + 1).compactMap { node -> Control? in
            guard !node.identifier.hasPrefix("controlcenter-"), !node.role.isEmpty,
                  ![kAXScrollBarRole, kAXSliderRole, kAXRadioButtonRole, kAXTextFieldRole].contains(node.role),
                  let shown = StatusBarControlValue.visibility(node.value),
                  canChange(node.element),
                  let name = node.title ?? label(node.element), !ownNames.contains(name) else { return nil }
            let exact = running.first { $0.bundleIdentifier == node.identifier }
            let named = running.filter {
                StatusBarTray.matchesApplication(name, runningName: $0.localizedName, bundleURL: $0.bundleURL)
            }
            let app = exact ?? (named.count == 1 ? named.first : nil)
            guard app?.processIdentifier != ProcessInfo.processInfo.processIdentifier else { return nil }
            return Control(item: Item(id: "app:" + name, title: name, symbol: "app", app: app,
                                      settingsBundleID: exact?.bundleIdentifier, shown: shown),
                           element: node.element, priority: StatusBarControlValue.priority(role: node.role))
        }
        let groups = Dictionary(grouping: entries, by: { $0.item.id })
        var added: Set<String> = []
        for entry in entries where added.insert(entry.item.id).inserted {
            guard let equivalent = groups[entry.item.id],
                  let preferred = equivalent.max(by: { $0.priority < $1.priority }) else { continue }
            // Settings may expose a switch and a proxy for the same row.
            if equivalent.filter({ $0.priority == preferred.priority }).allSatisfy({ $0.item.shown == preferred.item.shown }) {
                found.append(preferred)
            }
        }
        return found
    }

    private func settingsNodes(_ element: AXUIElement, depth: Int) -> [SettingsNode] {
        guard depth > 0 else { return [] }
        let keys = [kAXRoleAttribute, kAXIdentifierAttribute, kAXTitleAttribute, kAXDescriptionAttribute,
                    "AXLabel", kAXValueAttribute, kAXChildrenAttribute]
        var result: CFArray?
        guard AXUIElementCopyMultipleAttributeValues(element, keys as CFArray, [], &result) == .success,
              let attributes = result as? [Any], attributes.count == keys.count else { return [] }
        let node = SettingsNode(element: element, role: attributes[0] as? String ?? "",
                                identifier: attributes[1] as? String ?? "",
                                title: StatusBarControlValue.title(attributes[2...4].map { $0 as? String }),
                                value: attributes[5])
        let children = attributes[6] as? [AXUIElement] ?? []
        return [node] + children.flatMap { settingsNodes($0, depth: depth - 1) }
    }

    private func setShown(_ shown: Bool, control: Control) async -> Bool {
        guard let before = value(control.element) else { return false }
        if before == shown { return true }
        let press = kAXPressAction as CFString
        if control.item.isThirdParty {
            // An app switch can expose a writable AXValue without running its Settings action.
            let result = AXUIElementPerformAction(control.element, press)
            if result != .actionUnsupported && result != .notImplemented {
                return await waitForValue(shown, element: control.element)
            }
        }
        let key = kAXValueAttribute as CFString
        let raw: CFTypeRef? = attribute(control.element, kAXValueAttribute)
        let replacement: CFTypeRef
        if let text = raw as? String {
            replacement = (text == "0" || text == "1" ? (shown ? "1" : "0") : (shown ? "on" : "off")) as CFString
        } else if let raw, CFGetTypeID(raw) == CFBooleanGetTypeID() {
            replacement = shown ? kCFBooleanTrue : kCFBooleanFalse
        } else {
            replacement = NSNumber(value: shown ? 1 : 0)
        }
        var writable = DarwinBoolean(false)
        let setDirectly = AXUIElementIsAttributeSettable(control.element, key, &writable) == .success && writable.boolValue
            && AXUIElementSetAttributeValue(control.element, key, replacement) == .success
        if !setDirectly && (control.item.isThirdParty || AXUIElementPerformAction(control.element, press) != .success) {
            return false
        }
        return await waitForValue(shown, element: control.element)
    }

    private func waitForValue(_ shown: Bool, element: AXUIElement) async -> Bool {
        let deadline = ContinuousClock.now + .seconds(1)
        repeat {
            if value(element) == shown { return true }
            do { try await Task.sleep(for: .milliseconds(50)) } catch { return false }
        } while ContinuousClock.now < deadline
        return false
    }

    private static let systemIcons = [
        "controlcenter-wifi-id": "com.apple.menuextra.wifi",
        "controlcenter-battery-id": "com.apple.menuextra.battery",
        StatusBarTray.systemInputMenuID: "com.apple.menuextra.textinput"
    ]

    private struct NativeMarks {
        var system: [String: AXUIElement] = [:]
        var apps: [pid_t: AXUIElement] = [:]
        var labels: [String: AXUIElement] = [:]
    }

    private var seenOwners: [String: pid_t] = [:]
    private var glyphs: [String: Data] = [:]
    private var fallbackIcons: [String: NSImage] = [:]
    private var installedApps: [String: URL]?

    private func applicationRoot(for item: Item, running: [NSRunningApplication]) -> URL? {
        if let identifier = item.settingsBundleID,
           let exact = running.first(where: { $0.bundleIdentifier == identifier })?.bundleURL {
            return exact.standardizedFileURL
        }
        let named = running.compactMap { app -> URL? in
            guard StatusBarTray.matchesApplication(item.title, runningName: app.localizedName, bundleURL: app.bundleURL)
            else { return nil }
            return app.bundleURL
        }
        return (installedApplication(for: item.title) ?? item.app?.bundleURL ?? named.first { candidate in
            named.allSatisfy { StatusBarTray.belongsToApplication($0, root: candidate) }
        })?.standardizedFileURL
    }

    private func associatedApplications(for root: URL, independentRoots: [URL],
                                        running: [NSRunningApplication]) -> [NSRunningApplication] {
        running.filter { app in
            guard let bundle = app.bundleURL else { return false }
            return StatusBarTray.belongsToApplication(bundle, root: root, independentRoots: independentRoots)
        }
    }

    func drawnAfterHiding(_ item: Item) async -> Bool? {
        let running = NSWorkspace.shared.runningApplications
        guard let root = applicationRoot(for: item, running: running) else { return nil }
        let independentRoots = cachedControls.values.filter { $0.item.isThirdParty }.compactMap {
            applicationRoot(for: $0.item, running: running)
        }
        let owners = Set(associatedApplications(for: root, independentRoots: independentRoots, running: running)
            .map(\.processIdentifier))
        guard !owners.isEmpty else { return nil }
        var observation = StatusBarHideObservation(owners: owners)
        var drawn: Bool?
        // Take the first sample immediately. A second stable sample still confirms absence.
        for attempt in 0..<11 {
            if attempt > 0 {
                do { try await Task.sleep(for: .milliseconds(125)) } catch { return nil }
            }
            drawn = observation.record(renderedBars())
            if drawn == false { break }
        }
        return drawn
    }

    private func renderedBars() -> [[StatusBarEntry]]? {
        guard let agent = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.MenuBarAgent").first,
              let windows: [AXUIElement] = attribute(application(agent.processIdentifier), kAXWindowsAttribute)
        else { return nil }
        let displays = displayBounds()
        guard !displays.isEmpty else { return nil }
        var bars: [[StatusBarEntry]] = []
        for window in windows {
            var entries: [StatusBarEntry] = []
            for wrapper in children(window) {
                guard let frame = statusFrame(wrapper) else { return nil }
                if StatusBarTray.isRendered(frame, displays: []) &&
                    !StatusBarTray.isRendered(frame, displays: displays) { continue }
                guard let owner = renderedOwner(wrapper, agentPID: agent.processIdentifier, depth: 5) else { return nil }
                entries.append(StatusBarEntry(owner: owner, frame: frame))
            }
            bars.append(entries)
        }
        return bars
    }

    private func renderedOwner(_ element: AXUIElement, agentPID: pid_t, depth: Int) -> pid_t? {
        var pid: pid_t = 0
        guard depth > 0, AXUIElementGetPid(element, &pid) == .success else { return nil }
        if pid != agentPID { return pid }
        var raw: CFTypeRef?
        let result = AXUIElementCopyAttributeValue(element, kAXChildrenAttribute as CFString, &raw)
        switch result {
        case .noValue, .attributeUnsupported:
            return pid
        case .success:
            guard let children = raw as? [AXUIElement] else { return nil }
            guard let child = children.first else { return pid }
            return renderedOwner(child, agentPID: agentPID, depth: depth - 1)
        default:
            return nil
        }
    }

    func presence(for items: [Item], collected: Set<String>) -> [Item] {
        let marks = nativeMarks()
        let running = NSWorkspace.shared.runningApplications
        let inputMenuPID = running.first { $0.bundleIdentifier == "com.apple.TextInputMenuAgent" }?.processIdentifier
        let roots = Dictionary(uniqueKeysWithValues: items.filter(\.isThirdParty).compactMap { item in
            applicationRoot(for: item, running: running).map { (item.id, $0) }
        })
        let independentRoots = Array(roots.values)
        return items.map { oldItem in
            var item = oldItem
            let nativeID = Self.systemIcons[item.id]
            var associated: [NSRunningApplication] = []
            if let root = roots[item.id] {
                associated = associatedApplications(for: root, independentRoots: independentRoots, running: running)
                item.app = associated.first { $0.bundleURL?.standardizedFileURL == root }
                    ?? (associated.count == 1 ? associated.first : nil)
            } else if item.isThirdParty {
                item.app = nil
            }

            let owner = item.app?.processIdentifier
            let element = nativeID.flatMap { marks?.system[$0] }
                ?? (item.isSystemInputMenu ? inputMenuPID.flatMap { marks?.apps[$0] } : nil)
                ?? associated.lazy.compactMap { marks?.apps[$0.processIdentifier] }.first
                ?? (nativeID != nil && !item.isSystemInputMenu ? marks?.labels[item.title] : nil)
            let identity = nativeID == nil ? owner : 0
            var evidence = element
            if evidence == nil, let owner,
               marks == nil || (!item.shown && collected.contains(item.id) && seenOwners[item.id] != owner) {
                let app = application(owner)
                if let extras: AXUIElement = attribute(app, kAXExtrasMenuBarAttribute) {
                    evidence = children(extras).first
                }
            }
            if evidence != nil, let identity { seenOwners[item.id] = identity }
            if item.usesNativeGlyph, let evidence, glyphs[item.id] == nil {
                glyphs[item.id] = imageData(from: evidence)
            }
            item.glyph = glyphs[item.id]
            if nativeID == nil {
                if fallbackIcons[item.id] == nil {
                    fallbackIcons[item.id] = item.app?.icon
                        ?? installedApplication(for: item.title).map { NSWorkspace.shared.icon(forFile: $0.path) }
                }
                item.fallbackIcon = fallbackIcons[item.id]
            }
            item.drawn = marks == nil ? nil : element != nil
            item.online = StatusBarTray.isOnline(drawn: item.drawn,
                                                  shown: item.shown, collected: collected.contains(item.id),
                                                  running: identity != nil,
                                                  seen: identity != nil && seenOwners[item.id] == identity)
            return item
        }
    }

    private func nativeMarks() -> NativeMarks? {
        guard let agent = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.MenuBarAgent").first else { return nil }
        let agentPID = agent.processIdentifier
        let windows: [AXUIElement] = attribute(application(agentPID), kAXWindowsAttribute) ?? []
        let displays = displayBounds()
        var marks = NativeMarks()
        for window in windows {
            for element in children(window) {
                if let frame = statusFrame(element), !StatusBarTray.isRendered(frame, displays: displays) { continue }
                collectMarks(element, agentPID: agentPID, depth: 4, marks: &marks)
            }
        }
        return marks.system.isEmpty && marks.apps.isEmpty ? nil : marks
    }

    private func statusFrame(_ element: AXUIElement) -> CGRect? {
        var frame = CGRect.zero
        if let raw: AXValue = attribute(element, "AXFrame"), AXValueGetValue(raw, .cgRect, &frame) { return frame }
        var point = CGPoint.zero
        var size = CGSize.zero
        guard let position: AXValue = attribute(element, kAXPositionAttribute),
              let extent: AXValue = attribute(element, kAXSizeAttribute),
              AXValueGetValue(position, .cgPoint, &point), AXValueGetValue(extent, .cgSize, &size) else { return nil }
        return CGRect(origin: point, size: size)
    }

    private func displayBounds() -> [CGRect] {
        var count: UInt32 = 0
        guard CGGetActiveDisplayList(0, nil, &count) == .success else { return [] }
        var displays = Array(repeating: CGDirectDisplayID(), count: Int(count))
        guard CGGetActiveDisplayList(count, &displays, &count) == .success else { return [] }
        return displays.prefix(Int(count)).map(CGDisplayBounds)
    }

    private func collectMarks(_ element: AXUIElement, agentPID: pid_t, depth: Int, marks: inout NativeMarks) {
        var pid: pid_t = 0
        guard depth > 0, AXUIElementGetPid(element, &pid) == .success,
              pid != ProcessInfo.processInfo.processIdentifier else { return }
        if let id: String = attribute(element, kAXIdentifierAttribute), id.hasPrefix("com.apple.menuextra.") {
            marks.system[id] = element
            return
        }
        if pid != agentPID {
            marks.apps[pid] = element
            return
        }
        if attribute(element, kAXRoleAttribute) as String? == kAXButtonRole, let name = label(element) {
            marks.labels[name] = element
        }
        for child in children(element) {
            collectMarks(child, agentPID: agentPID, depth: depth - 1, marks: &marks)
        }
    }

    private func imageData(from element: AXUIElement) -> Data? {
        guard let raw: CFTypeRef = attribute(element, "AXImage") else { return nil }
        if let image = raw as? NSImage, image.isValid { return image.tiffRepresentation }
        if CFGetTypeID(raw) == CGImage.typeID {
            let image = raw as! CGImage
            return NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])
        }
        return nil
    }

    private func installedApplication(for title: String) -> URL? {
        if installedApps == nil {
            let fileManager = FileManager.default
            let folders = fileManager.urls(for: .applicationDirectory, in: [.localDomainMask, .systemDomainMask, .userDomainMask])
                + fileManager.urls(for: .libraryDirectory, in: [.localDomainMask, .userDomainMask])
                    .map { $0.appendingPathComponent("Input Methods", isDirectory: true) }
            var byName: [String: URL] = [:]
            var ambiguous: Set<String> = []
            for folder in folders {
                let applications = (try? fileManager.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil,
                                                                         options: .skipsHiddenFiles)) ?? []
                for url in applications where url.pathExtension == "app" {
                    let bundle = Bundle(url: url)
                    let names = [url.deletingPathExtension().lastPathComponent,
                                 bundle?.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String,
                                 bundle?.object(forInfoDictionaryKey: "CFBundleName") as? String]
                    for name in names.compactMap({ $0 }) {
                        if let previous = byName[name], previous != url { ambiguous.insert(name) }
                        byName[name] = url
                    }
                }
            }
            installedApps = byName.filter { !ambiguous.contains($0.key) }
        }
        return installedApps?[title]
    }

    private func application(_ pid: pid_t) -> AXUIElement {
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, 0.15)
        return app
    }

    private func label(_ element: AXUIElement) -> String? {
        let keys = [kAXTitleAttribute, kAXDescriptionAttribute, "AXLabel", kAXHelpAttribute]
        if let result = StatusBarControlValue.title(keys.map({ attribute(element, $0) as String? })) { return result }
        if let titleElement: AXUIElement = attribute(element, kAXTitleUIElementAttribute) {
            let title: String? = attribute(titleElement, kAXValueAttribute) ?? attribute(titleElement, kAXTitleAttribute)
            if let result = StatusBarControlValue.title([title]) { return result }
        }
        return nil
    }

    private func value(_ element: AXUIElement) -> Bool? {
        StatusBarControlValue.visibility(attribute(element, kAXValueAttribute) as AnyObject?)
    }

    private func canChange(_ element: AXUIElement) -> Bool {
        var actions: CFArray?
        if AXUIElementCopyActionNames(element, &actions) == .success,
           (actions as? [String])?.contains(kAXPressAction) == true { return true }
        var settable = DarwinBoolean(false)
        return AXUIElementIsAttributeSettable(element, kAXValueAttribute as CFString, &settable) == .success
            && settable.boolValue
    }

    private func children(_ element: AXUIElement) -> [AXUIElement] {
        attribute(element, kAXChildrenAttribute) ?? []
    }

    private func attribute<T>(_ element: AXUIElement, _ key: String) -> T? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, key as CFString, &value) == .success else { return nil }
        return value as? T
    }
}
