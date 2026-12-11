import AppKit
import SwiftUI
import UniformTypeIdentifiers
import Observation

@Observable
final class PluginManager {
    static let samplePublisher = Data(base64Encoded: "SekaDkqLEn9i4PZkMQddcQ2+TcsC36JLuSyz0DKQkUY=")!
    var sample: PluginPackage? {
        let installed = store.items.first { $0.id == PluginManifest.keepAwakeID }?.package
        if let installed, installed.manifest.program != nil { return installed }
        return nil
    }
    private var webWindows: [String: WebPluginWindow] = [:]
    private var closing: Set<String> = []
    private var helpers: [String: Set<pid_t>] = [:]
    private var launching: Set<String> = []
    private(set) var installingID: String?
    private(set) var downloadProgress: Progress?
    private(set) var verifyingPackage = false
    var installing: Bool { installingID != nil }
    var readyForHostUpdate: Bool { !installing && startingWorkers.isEmpty && !store.items.contains { $0.package.manifest.opensWindow && windowIsOpen($0.id) } }
    let store: PluginStore
    private var startingWorkers: [String: PluginWorker] = [:]
    private var running: [String: PluginWorker] = [:]

    private let defaults: UserDefaults
    private static let usageKey = "menuAppUseCounts.v1"
    private(set) var menuUseCounts: [String: Int]

    init(directory: URL = URL.applicationSupportDirectory.appending(path: "local.niuma.prototype/Plugins"),
         defaults: UserDefaults = .standard) {
        self.defaults = defaults
        menuUseCounts = defaults.dictionary(forKey: Self.usageKey) as? [String: Int] ?? [:]
        store = PluginStore(directory: directory, officialKey: Self.samplePublisher)
    }

    func recordMenuUse(_ id: String) {
        menuUseCounts[id, default: 0] += 1
        defaults.set(menuUseCounts, forKey: Self.usageKey)
    }

    static func menuResults(_ enabled: [InstalledPlugin], query: String, counts: [String: Int]) -> [InstalledPlugin] {
        let words = query.split(whereSeparator: { $0.isWhitespace })
        return enabled.filter { item in
            guard !words.isEmpty else { return true }
            let manifest = item.package.manifest
            let fields = Array(manifest.name.values) + Array((manifest.summary ?? [:]).values)
            return words.allSatisfy { word in
                fields.contains { $0.range(of: String(word), options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive]) != nil }
            }
        }.sorted { lhs, rhs in
            let left = counts[lhs.id, default: 0], right = counts[rhs.id, default: 0]
            if left != right { return left > right }
            return lhs.package.manifest.opensWindow && !rhs.package.manifest.opensWindow
        }
    }

    private func windowIsOpen(_ id: String) -> Bool {
        closing.contains(id) || webWindows[id] != nil || launching.contains(id) || !NSRunningApplication.runningApplications(withBundleIdentifier: "local.niuma.plugin." + id).isEmpty
    }

    @MainActor
    func launchWindow(_ selected: InstalledPlugin, parent panel: NSWindow?, fromMenu: Bool = false) async throws -> Bool {
        // A SwiftUI button can retain its row from before a grant or revocation.
        // Match the signed package, then use the store's current permission.
        guard let item = store.items.first(where: { $0.id == selected.id && $0.enabled && $0.package.bytes == selected.package.bytes })
        else { throw PluginError.changed }
        if item.package.manifest.isWindow && !item.filesAllowed {
            let native = item.package.manifest.authorWindow
            guard await PluginPermissionPrompt.request(
                title: L10n.text(native ? "允许运行“%@”？" : "允许“%@”处理所选文件？", item.package.manifest.displayName),
                detail: L10n.text(native ? "原生应用以当前用户权限运行，可以访问文件和网络。请确认信任此作者。" : "在本机读取所选文件并导出结果。"),
                parent: panel, fromMenu: fromMenu
            ), store.items.contains(where: { $0.enabled && $0.package.bytes == item.package.bytes }) else { return false }
            try setFileAccess(item.id, true)
        }
        try await openApplication(item.id)
        recordMenuUse(item.id)
        return true
    }

    @MainActor
    func openApplication(_ id: String) async throws {
        guard !closing.contains(id), installingID != id, let item = store.items.first(where: { $0.id == id &&  $0.enabled && $0.package.manifest.opensWindow }) else { throw PluginError.storage }
        if item.package.manifest.format == 4 {
            if let existing = webWindows[id] { existing.window.makeKeyAndOrderFront(nil); NSApp.activate(); return }
            guard launching.insert(id).inserted else { throw PluginError.changed }
            defer { launching.remove(id) }
            let rules = try await WebPluginWindow.rules()
            guard store.items.contains(where: { $0.id == id && $0.enabled && $0.package.bytes == item.package.bytes }) else { throw PluginError.changed }
            let controller = try WebPluginWindow(package: item.package, rules: rules)
            try await controller.waitForContent()
            webWindows[id] = controller
            controller.didClose = { [weak self] in self?.webWindows[id] = nil }
            controller.window.makeKeyAndOrderFront(nil)
            NSApp.activate()
            return
        }
        guard item.filesAllowed else { throw PluginError.fileAccess }
        guard launching.insert(id).inserted else { throw PluginError.changed }
        defer { launching.remove(id) }
        // Verifying the sealed bundle can take time for tools with large offline components.
        let url = try await Task.detached(priority: .userInitiated) { [store] in
            try store.verifiedApplication(for: item.package)
        }.value
        let launched = NSRunningApplication.runningApplications(withBundleIdentifier: "local.niuma.plugin." + id)
        if launched.contains(where: { $0.bundleURL?.resolvingSymlinksInPath().path != url.resolvingSymlinksInPath().path }) {
            throw PluginError.windowOpen
        }
        let config = NSWorkspace.OpenConfiguration()
        if item.package.manifest.managedWindow != nil {
            config.environment = try store.managedEnvironment(item.package)
        }
        // Let Launch Services present the window and transfer keyboard focus together.
        // Activating an accessory process again after its window appears can drop the menu bar.
        if NSApplication.shared.isActive {
            NSApplication.shared.yieldActivation(toApplicationWithBundleIdentifier: "local.niuma.plugin." + id)
        }
        config.activates = true
        let app = try await NSWorkspace.shared.openApplication(at: url, configuration: config)
        let deadline = ContinuousClock.now.advanced(by: .seconds(20))
        while !Self.hasVisibleWindow(pid: app.processIdentifier) {
            guard !app.isTerminated else { throw PluginError.launchFailed }
            guard ContinuousClock.now < deadline else { throw PluginError.launchTimeout }
            try await Task.sleep(for: .milliseconds(120))
        }
        if item.package.manifest.managedWindow != nil && app.activationPolicy != .accessory {
            app.terminate()
            throw PluginError.launchFailed
        }
        // Some tools create their panel after launch and never activate themselves.
        // Give the pending workspace activation time to settle before a single fallback.
        if !app.isActive {
            try await Task.sleep(for: .milliseconds(240))
            if !app.isActive && !app.isTerminated { app.activate(options: []) }
        }
        while !app.isActive {
            guard !app.isTerminated else { throw PluginError.launchFailed }
            guard ContinuousClock.now < deadline else { throw PluginError.launchTimeout }
            try await Task.sleep(for: .milliseconds(60))
        }
    }

    private static func hasVisibleWindow(pid: pid_t) -> Bool {
        let windows = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]]
        return windows?.contains { window in
            guard window[kCGWindowOwnerPID as String] as? pid_t == pid,
                  let layer = window[kCGWindowLayer as String] as? Int,
                  layer == NSWindow.Level.normal.rawValue || layer == NSWindow.Level.floating.rawValue,
                  let bounds = window[kCGWindowBounds as String] as? [String: NSNumber],
                  (window[kCGWindowAlpha as String] as? NSNumber)?.doubleValue != 0 else { return false }
            return (bounds["Width"]?.intValue ?? 0) > 1 && (bounds["Height"]?.intValue ?? 0) > 1
        } ?? false
    }

    func setFileAccess(_ id: String, _ allowed: Bool) throws {
        if !allowed && windowIsOpen(id) { throw PluginError.windowOpen }
        try store.setFileAccess(id, allowed)
    }

    func active(_ id: String) -> Bool { running[id]?.isRunning == true }

    func starting(_ id: String) -> Bool { startingWorkers[id] != nil }

    private func stopWorker(_ id: String) {
        startingWorkers.removeValue(forKey: id)?.stop()
        running.removeValue(forKey: id)?.stop()
    }

    @MainActor
    func toggle(_ id: String, on: Bool) async throws {
        guard let item = store.items.first(where: { $0.id == id && $0.enabled }) else { throw PluginError.storage }
        if !on {
            stopWorker(id)
            return
        }
        let needsPower = item.requestedAccess.contains(.power)
        if needsPower {
            guard item.powerDecision != false else { throw PluginError.permission }
            if item.powerDecision == nil { try store.setPowerAllowed(id, true) }
        }
        if active(id) || starting(id) { return }
        // Legacy descriptors use the independently installed official worker.
        guard let code = item.package.manifest.program ?? sample?.manifest.program else { throw MarketError.legacyWorker }
        let scope: PluginWorker.Scope = item.package.manifest.format == 5
            ? .author(power: needsPower) : .reviewed
        let worker = try PluginWorker(program: code, scope: scope) { [weak self] ended in
            if self?.running[id] === ended { self?.running.removeValue(forKey: id) }
        }
        startingWorkers[id] = worker
        defer { if startingWorkers[id] === worker { startingWorkers.removeValue(forKey: id) } }
        do {
            try await worker.waitUntilReady()
            guard worker.isRunning else { throw PluginError.worker }
        } catch {
            guard startingWorkers[id] === worker else { throw CancellationError() }
            worker.stop()
            throw error
        }
        guard startingWorkers[id] === worker else { throw CancellationError() }
        running[id] = worker
    }

    func setPowerAllowed(_ id: String, _ allowed: Bool) throws {
        if !allowed { stopWorker(id) }
        try store.setPowerAllowed(id, allowed)
    }

    func workerPID(_ id: String) -> Int32? { running[id]?.pid }

    func install(_ package: PluginPackage) throws {
        if windowIsOpen(package.id) { throw PluginError.windowOpen }
        guard !active(package.id) && !starting(package.id) else { throw PluginError.active }
        try store.install(package)
    }

    @MainActor
    func installFromPanel(_ package: PluginPackage) async throws {
        guard !installing else { throw PluginError.changed }
        installingID = package.id
        defer { installingID = nil }
        try await commitFromPanel(package)
    }

    @MainActor
    func installFromMarket(_ entry: MarketEntry, directory: URL, hostBuild: Int = PluginMarket.hostBuild, session: URLSession = .shared) async throws {
        guard !installing else { throw PluginError.changed }
        guard MarketClient.current.supports(entry) else { throw MarketError.platform }
        let installed = store.items.first { $0.id == entry.id }?.package.manifest.build
        switch entry.state(installed: installed, host: hostBuild) {
        case .incompatible: throw MarketError.incompatible
        case .installed: throw PluginError.version
        case .install, .update: break
        }
        if windowIsOpen(entry.id) && store.items.first(where: { $0.id == entry.id })?.package.manifest.managedWindow == nil { throw PluginError.windowOpen }
        if active(entry.id) || starting(entry.id) { throw PluginError.active }
        installingID = entry.id
        defer {
            installingID = nil
            downloadProgress = nil
            verifyingPackage = false
        }
        let key = store.officialKey
        // Window archives are streamed during staging, after verification returns.
        var downloaded: URL?
        defer { if let downloaded { try? FileManager.default.removeItem(at: downloaded) } }
        func readPackage(at directory: URL) async throws -> PluginPackage {
            verifyingPackage = directory.isFileURL
            if directory.isFileURL {
                return try await Task.detached(priority: .userInitiated) {
                    try entry.package(in: directory, publisher: key)
                }.value
            }
            let progress = Progress(totalUnitCount: entry.size)
            downloadProgress = progress
            let file = try await PluginMarket.download(entry.filename, from: directory, limit: entry.size, session: session, progress: progress)
            downloadProgress = nil
            verifyingPackage = true
            do {
                let validated = try await Task.detached(priority: .userInitiated) {
                    try entry.verifiedPackage(at: file, publisher: key)
                }.value
                downloaded = file
                return validated
            } catch {
                try? FileManager.default.removeItem(at: file)
                throw error
            }
        }
        let package: PluginPackage
        if let preferred = RepositorySource.allCases.first(where: { $0.store == directory }) {
            let (source, verified) = try await preferred.read { try await readPackage(at: $0.store) }
            try Task.checkCancellation()
            source.remember()
            package = verified
        } else {
            package = try await readPackage(at: directory)
        }
        try Task.checkCancellation()
        verifyingPackage = false
        try await commitFromPanel(package)
    }

    @MainActor
    private func commitFromPanel(_ package: PluginPackage) async throws {
        guard package.manifest.isWindow else { try install(package); return }
        try store.validateInstall(package)
        let destination = store.applicationURL(package)
        let stage = try await Task.detached(priority: .userInitiated) {
            try package.stageApplication(beside: destination)
        }.value
        defer { try? FileManager.default.removeItem(at: stage) }
        if let old = store.items.first(where: { $0.id == package.id }) {
            try await closeManaged(old)
        }
        guard !windowIsOpen(package.id) else { throw PluginError.windowOpen }
        try store.install(package, stagedApplication: stage)
    }

    func enable(_ id: String, on: Bool) throws {
        if !on && windowIsOpen(id) { throw PluginError.windowOpen }
        if !on { stopWorker(id) }
        try store.setEnabled(id, on)
    }

    // Only ask the installed app to quit. A refusal, active download or surviving
    // helper blocks removal; never kill an unrelated process by name.
    @MainActor
    private func closeManaged(_ item: InstalledPlugin) async throws {
        let id = item.id
        guard store.items.contains(where: { $0.package.bytes == item.package.bytes }) else { throw PluginError.changed }
        guard item.package.manifest.managedWindow != nil else { return }
        guard !launching.contains(id), closing.insert(id).inserted else { throw PluginError.changed }
        defer { closing.remove(id) }
        let apps = NSRunningApplication.runningApplications(withBundleIdentifier: "local.niuma.plugin." + id)
        let path = store.applicationURL(item.package).resolvingSymlinksInPath().path
        guard apps.allSatisfy({ $0.bundleURL?.resolvingSymlinksInPath().path == path }) else { throw PluginError.windowOpen }
        var queue = apps.map { $0.processIdentifier }
        var seen = Set(queue)
        while let pid = queue.popLast() {
            var children = [pid_t](repeating: 0, count: 4096)
            let count = children.withUnsafeMutableBytes { proc_listchildpids(pid, $0.baseAddress, Int32($0.count)) }
            guard count >= 0, count < children.count, seen.count < 4096 else { throw PluginError.windowOpen }
            for child in children where child > 0 && seen.insert(child).inserted {
                helpers[id, default: []].insert(child)
                queue.append(child)
            }
        }
        for app in apps where !app.isTerminated {
            guard app.terminate() else { throw PluginError.windowOpen }
        }
        let deadline = ContinuousClock.now.advanced(by: .seconds(12))
        while apps.contains(where: { !$0.isTerminated }) ||
                (helpers[id] ?? []).contains(where: { kill($0, 0) == 0 || errno != ESRCH }) {
            guard ContinuousClock.now < deadline else { throw PluginError.windowOpen }
            try await Task.sleep(for: .milliseconds(100))
        }
        helpers[id] = nil
    }

    @MainActor
    func changeEnabled(_ item: InstalledPlugin, on: Bool) async throws {
        guard installingID != item.id, !closing.contains(item.id) else { throw PluginError.changed }
        if !on { try await closeManaged(item) }
        try enable(item.id, on: on)
    }

    @MainActor
    func uninstall(_ item: InstalledPlugin, keepData: Bool = false) async throws {
        guard installingID != item.id else { throw PluginError.changed }
        try await closeManaged(item)
        try remove(item.id, keepData: keepData)
    }

    func remove(_ id: String, keepData: Bool = false) throws {
        if windowIsOpen(id) { throw PluginError.windowOpen }
        stopWorker(id)
        try store.remove(id, keepData: keepData)
        if menuUseCounts.removeValue(forKey: id) != nil {
            defaults.set(menuUseCounts, forKey: Self.usageKey)
        }
    }

    func stopAll() {
        for worker in startingWorkers.values { worker.stop() }
        startingWorkers.removeAll()
        for session in running.values { session.stop() }
        running.removeAll()
        for item in store.items where item.package.manifest.isWindow {
            let url = store.applicationURL(item.package).resolvingSymlinksInPath()
            let apps = NSRunningApplication.runningApplications(withBundleIdentifier: "local.niuma.plugin." + item.id)
            for app in apps where app.bundleURL?.resolvingSymlinksInPath().path == url.path { app.terminate() }
        }
    }
}

private typealias LocalState = SwiftUI.State

struct PluginManagementView: View {
    let manager: PluginManager
    @Binding var tab: Int
    let allowInstallation: () -> Bool
    private struct InstallConfirmation {
        let title: String
        let button: String
        let message: String
        let install: () -> Void
    }
    @LocalState private var pending: InstallConfirmation?
    @LocalState private var keepSettings = false
    @LocalState private var uninstallItem: InstalledPlugin?
    @LocalState private var failure: String?

    @LocalState private var operation: (id: String, name: String, title: String)?
    @LocalState private var dropTargeted = false
    @LocalState private var permissionItem: InstalledPlugin?
    @LocalState private var market: PluginMarket?
    @LocalState private var marketMessage: String?
    @LocalState private var refreshID = UUID()

    @LocalState private var searchText = ""
    @LocalState private var submittedSearch = ""
    @LocalState private var selectedResult: String?
    @LocalState private var editingSearch = false
    @LocalState private var highlightedID: String?
    @LocalState private var focusRequest = 0

    @LocalState private var source = RepositorySource.preferred
    @LocalState private var openingID: String?
    @LocalState private var pageLimit = PluginMarket.pageSize
    @LocalState private var pageFailed = false
    @LocalState private var pageRetry = UUID()

    private struct PageRequest: Equatable {
        let catalog: UUID
        let retry: UUID
        let query: String
        let limit: Int
    }

    private var pageRequest: PageRequest? {
        guard tab == 0, selectedResult == nil, market?.pages?.isEmpty == false else { return nil }
        return PageRequest(catalog: refreshID, retry: pageRetry, query: submittedSearch, limit: pageLimit)
    }

    private var visibleEntries: [MarketEntry] {
        market?.matching(submittedSearch, selected: selectedResult, limit: pageLimit) ?? []
    }

    private var matchingInstalled: [InstalledPlugin] {
        let words = submittedSearch.split(whereSeparator: { $0.isWhitespace })
        return manager.store.items.filter { item in
            let m = item.package.manifest
            let fields = Array(m.name.values) + Array((m.summary ?? [:]).values) +
                [m.displaySummary, item.package.authorName(officialKey: manager.store.officialKey)]
            return words.allSatisfy { word in
                fields.contains { $0.range(of: String(word), options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive]) != nil }
            }
        }
    }

    private var installedResults: [InstalledPlugin] {
        matchingInstalled.filter { selectedResult == nil || selectedResult == $0.id }
    }

    private var canReceiveDrop: Bool {
        operation == nil && !manager.installing && pending == nil && uninstallItem == nil &&
            permissionItem == nil && failure == nil
    }

    private func confirmInstall(id: String, name: String, summary: String, author: String,
                                access: String, install: @escaping @MainActor () async throws -> Void) {
        guard allowInstallation() else { return }
        let updating = manager.store.items.contains { $0.id == id }
        pending = InstallConfirmation(
            title: L10n.text(updating ? "确认更新%@？" : "确认安装%@？", name),
            button: L10n.text(updating ? "更新" : "安装"),
            message: summary + "\n\n" + L10n.text("作者：%@", author) + "\n" + L10n.text(access),
            install: { startInstallation(id: id, name: name, perform: install) }
        )
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 0) {
                Picker(L10n.text("应用管理"), selection: $tab) {
                    Text(L10n.text("应用市场")).tag(0)
                    Text(L10n.text("已安装")).tag(1)
                }.pickerStyle(.segmented).labelsHidden().fixedSize()
                Spacer(minLength: 20)
                searchField
                    .frame(minWidth: 145, idealWidth: 208, maxWidth: 208)
                    .layoutPriority(1)
                    .overlay(alignment: .topTrailing) {
                        if editingSearch {
                            searchSuggestions.frame(width: 260).offset(y: 30)
                        }
                    }
                Button(action: choosePackage) {
                    Label(L10n.text("从文件安装…"), systemImage: "square.and.arrow.down")
                        .frame(height: 24).contentShape(Rectangle())
                }
                .buttonStyle(.borderless).fixedSize()
                .disabled(!canReceiveDrop)
                .padding(.leading, 16)
                .help(L10n.text("也可以将 .phk 文件拖到此页安装。"))
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 10)
            .zIndex(1)
            Group {
                if tab == 0 {
                    marketPage
                } else {
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 0) { installedPage }
                            .padding(.horizontal, 20)
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            if tab == 0 {
                HStack {
                    Spacer()
                    Menu {
                        ForEach(RepositorySource.allCases, id: \.self) { choice in
                            Button {
                                source = choice
                                refreshID = UUID()
                            } label: {
                                if market != nil && source == choice {
                                    Label(choice.title, systemImage: "checkmark")
                                } else {
                                    Text(choice.title)
                                }
                            }
                        }
                    } label: {
                        Text(market == nil ? L10n.text("选择镜像") : source.title)
                    }
                    .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
                    .disabled(manager.installing || operation != nil)
                    .controlSize(.mini).font(.system(size: 11)).foregroundStyle(.secondary).opacity(0.8)
                    .help(L10n.text("应用市场和 NiMa 更新来源"))
                }.padding(.horizontal, 20).padding(.vertical, 9)
            }
            let showProgress = operation != nil && (tab != 0 || !visibleEntries.contains { $0.id == operation?.id })
            if showProgress, let operation {
                HStack {
                    Text(verbatim: operation.name).lineLimit(1)
                    installationStatus(operation.title)
                    Spacer()
                }.controlSize(.small).padding(.horizontal, 20).padding(.vertical, 10)
            }
        }
        .task(id: refreshID) { await loadMarket() }
        .task(id: pageRequest) { await loadPages() }
        .onChange(of: tab) { submitSearch() }
        .background(Color(nsColor: .controlBackgroundColor))
        .contentShape(Rectangle())
        .overlay {
            if dropTargeted && canReceiveDrop {
                ZStack {
                    RoundedRectangle(cornerRadius: 10)
                        .fill(.regularMaterial)
                    RoundedRectangle(cornerRadius: 10)
                        .strokeBorder(Color.accentColor, style: StrokeStyle(lineWidth: 2, dash: [6, 4]))
                    Label(L10n.text("松开以检查 .phk 安装包"), systemImage: "square.and.arrow.down")
                        .font(.headline)
                }
                .padding(8)
                .allowsHitTesting(false)
            }
        }
        .dropDestination(for: URL.self) { urls, _ in
            guard canReceiveDrop, allowInstallation() else { return false }
            return review { try PluginPackage.readDropped(urls) }
        } isTargeted: { dropTargeted = $0 }
        .frame(minWidth: 520, minHeight: 300)
        .sheet(item: $permissionItem) { item in
            PluginPermissionsView(manager: manager, id: item.id)
        }
        .alert(pending?.title ?? "", isPresented: Binding(get: { pending != nil }, set: { if !$0 { pending = nil } }),
               presenting: pending) { confirmation in
            Button(confirmation.button, action: confirmation.install)
            Button(L10n.text("取消"), role: .cancel) {}
        } message: { confirmation in
            Text(verbatim: confirmation.message)
        }
        .sheet(item: $uninstallItem) { item in
            VStack(alignment: .leading, spacing: 20) {
                Text(L10n.text("卸载“%@”？", item.package.manifest.displayName)).font(.headline)
                if item.package.manifest.managedWindow != nil {
                    Text(L10n.text("将退出应用并清理缓存和组件。保存在应用外的文件会保留。"))
                        .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    Toggle(L10n.text("保留设置和应用数据"), isOn: $keepSettings).toggleStyle(.checkbox)
                }
                HStack {
                    Spacer()
                    Button(L10n.text("卸载"), role: .destructive) {
                        uninstallItem = nil
                        let retain = keepSettings
                        Task {
                            do { try await manager.uninstall(item, keepData: retain) }
                            catch { failure = error.localizedDescription }
                        }
                    }
                    Button(L10n.text("取消")) { uninstallItem = nil }
                        .keyboardShortcut(.defaultAction)
                }
            }
            .padding(20).frame(width: 340)
            .background {
                // The visible default button handles Return. Escape must also dismiss without removing the app.
                Button(L10n.text("取消")) { uninstallItem = nil }
                    .keyboardShortcut(.cancelAction)
                    .frame(width: 0, height: 0).clipped().accessibilityHidden(true)
            }
        }
        .alert(L10n.text("插件操作失败"), isPresented: Binding(get: { failure != nil }, set: { if !$0 { failure = nil } })) {
            Button(L10n.text("好")) { }
        } message: { Text(failure ?? "") }
    }

    @ViewBuilder private var installedPage: some View {
        if manager.store.hasUnreadableItems {
            Text(L10n.text("部分插件记录无效，已暂停加载。")).foregroundStyle(.secondary).padding(.vertical)
        }
        if manager.store.loadFailed {
            Text(PluginError.storage.localizedDescription).padding(.vertical)
        } else if manager.store.items.isEmpty {
            Text(L10n.text("尚未安装插件。")).foregroundStyle(.secondary).padding(.vertical)
        }
        let results = installedResults
        if results.isEmpty && !manager.store.items.isEmpty {
            Text(L10n.text("没有找到匹配的应用")).foregroundStyle(.secondary).padding(.vertical)
        }
        ForEach(results) { item in
            installedRow(item)
        }
    }

    private func installedRow(_ item: InstalledPlugin) -> some View {
        let manifest = item.package.manifest
        let listing = market?.entries.first { $0.id == item.id && $0.build == manifest.build &&
            ($0.authorKey ?? manager.store.officialKey) == item.package.publisher }
        return HStack(spacing: 12) {
            PluginGlyph(package: item.package)
            appInfo(name: manifest.displayName, summary: manifest.displaySummary,
                    author: item.package.authorName(officialKey: manager.store.officialKey),
                    version: item.package.marketVersion ?? listing?.displayVersion ?? String(manifest.build), size: item.package.packageSize)
            if openingID == item.id || manager.starting(item.id) {
                ProgressView().controlSize(.mini).frame(width: 48)
            } else {
                Button(L10n.text(manager.active(item.id) ? "关闭" : "打开")) { launch(item) }
                    .disabled(!item.enabled || openingID != nil)
            }
            HappyHorseSwitch(title: L10n.text("启用插件"), isOn: Binding(get: { item.enabled }, set: { on in
                Task {
                    do { try await manager.changeEnabled(item, on: on) }
                    catch { failure = error.localizedDescription }
                }
            })).help(L10n.text(item.enabled ? "禁用应用" : "启用应用"))
            Menu {
                Button { permissionItem = item } label: { Label(L10n.text("查看授权"), systemImage: "checkmark.shield") }
                Button(role: .destructive) { keepSettings = false; uninstallItem = item } label: { Label(L10n.text("卸载"), systemImage: "trash") }
            } label: {
                Image(systemName: "ellipsis").frame(width: 20, height: 22)
            }.menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
                .accessibilityLabel(L10n.text("更多操作")).help(L10n.text("更多操作"))
        }.controlSize(.small).padding(.vertical, 12)
            .disabled(operation?.id == item.id || manager.installingID == item.id)
    }

    private func launch(_ item: InstalledPlugin) {
        guard openingID == nil else { return }
        let parent = NSApp.keyWindow
        openingID = item.id
        Task { @MainActor in
            defer { openingID = nil }
            do {
                if item.package.manifest.opensWindow {
                    _ = try await manager.launchWindow(item, parent: parent)
                } else {
                    try await manager.toggle(item.id, on: !manager.active(item.id))
                    manager.recordMenuUse(item.id)
                }
            } catch is CancellationError { return }
            catch PluginError.permission { permissionItem = item }
            catch { failure = error.localizedDescription }
        }
    }

    @MainActor
    private func loadMarket() async {
        market = nil
        pageFailed = false
        pageLimit = PluginMarket.pageSize
        marketMessage = nil
        do {
            let (connected, result) = try await source.read {
                try await PluginMarket.browse(source: $0, key: manager.store.officialKey)
            }
            try Task.checkCancellation()
            source = connected
            connected.remember()
            market = result
        } catch {
            guard !Task.isCancelled else { return }
            if case MarketError.catalog = error {
                marketMessage = L10n.text("应用清单未通过校验，请稍后重试。")
            } else {
                marketMessage = L10n.text("无法获取 NiMaStore 的应用列表，请检查网络连接后重试。")
            }
        }
    }

    @MainActor
    private func loadPages() async {
        guard let request = pageRequest else { return }
        pageFailed = false
        do {
            if !request.query.isEmpty, visibleEntries.count < request.limit {
                try await Task.sleep(for: .milliseconds(300))
                // Search the pinned snapshot in one request instead of scanning many small pages.
                if let hash = market?.searchCatalogHash {
                    if let snapshot = try? await PluginMarket.fetch(directory: source.store, key: manager.store.officialKey,
                                                                    expectedHash: hash), snapshot.pages == nil {
                        try Task.checkCancellation()
                        guard request == pageRequest else { return }
                        market = snapshot
                        return
                    }
                    try Task.checkCancellation()
                }
            }
            while request == pageRequest, let digest = market?.pages?.first, visibleEntries.count < request.limit {
                let (connected, entries) = try await source.read {
                    try await PluginMarket.fetchPage(digest, from: $0, key: manager.store.officialKey)
                }
                try Task.checkCancellation()
                guard request == pageRequest else { return }
                try market?.appendPage(entries, digest: digest)
                if connected != source {
                    source = connected
                    connected.remember()
                }
            }
        } catch {
            if !Task.isCancelled && request == pageRequest { pageFailed = true }
        }
    }

    private struct Suggestion: Identifiable {
        let id: String
        let name: String
        let entry: MarketEntry?
        let item: InstalledPlugin?
    }

    private var suggestions: [Suggestion] {
        if tab == 1 {
            return matchingInstalled.prefix(6).map {
                Suggestion(id: $0.id, name: $0.package.manifest.displayName, entry: nil, item: $0)
            }
        }
        return (market?.matching(searchText, selected: nil, limit: 6) ?? []).map { entry in
            Suggestion(id: entry.id, name: entry.localized(entry.name), entry: entry,
                       item: manager.store.items.first { $0.id == entry.id })
        }
    }

    private func dismissSuggestions() {
        editingSearch = false
        highlightedID = nil
    }

    private func submitSearch(_ suggestion: Suggestion? = nil) {
        if let suggestion { searchText = suggestion.name }
        submittedSearch = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        pageLimit = PluginMarket.pageSize
        selectedResult = suggestion?.id
        dismissSuggestions()
    }

    private func editSearch(_ text: String) {
        searchText = text
        submittedSearch = text.trimmingCharacters(in: .whitespacesAndNewlines)
        selectedResult = nil
        highlightedID = nil
        editingSearch = !submittedSearch.isEmpty
        pageLimit = PluginMarket.pageSize
    }

    private func searchCommand(_ selector: Selector) -> Bool {
        switch selector {
        case #selector(NSResponder.moveDown(_:)), #selector(NSResponder.moveUp(_:)):
            let items = suggestions
            guard !items.isEmpty else { return false }
            let down = selector == #selector(NSResponder.moveDown(_:))
            let index = items.firstIndex { $0.id == highlightedID }
            let next = index.map { ($0 + (down ? 1 : -1) + items.count) % items.count }
            highlightedID = items[next ?? (down ? 0 : items.count - 1)].id
            editingSearch = true
        case #selector(NSResponder.insertNewline(_:)):
            submitSearch(editingSearch ? suggestions.first { $0.id == highlightedID } : nil)
        case #selector(NSResponder.cancelOperation(_:)):
            if editingSearch && !suggestions.isEmpty { dismissSuggestions() }
            else if !searchText.isEmpty { editSearch("") }
            else { return false }
        default: return false
        }
        return true
    }

    private var searchField: some View {
        MarketSearchField(text: searchText, focusRequest: focusRequest, edit: editSearch,
                          command: searchCommand, endEditing: dismissSuggestions)
            .frame(height: 24)
            .background {
                Button(L10n.text("搜索应用")) { focusRequest += 1 }
                    .keyboardShortcut("f", modifiers: .command)
                    .frame(width: 0, height: 0).clipped().accessibilityHidden(true)
            }
    }

    @ViewBuilder private var searchSuggestions: some View {
        let items = suggestions
        if !items.isEmpty {
            VStack(alignment: .leading, spacing: 0) {
                ForEach(items) { choice in
                    Button { submitSearch(choice) } label: {
                        HStack {
                            if let entry = choice.entry {
                                MarketGlyph(entry: entry, source: source, size: 23)
                            } else if let item = choice.item {
                                PluginIcon(package: item.package, size: 23) {
                                    Image(systemName: "square.grid.2x2")
                                }
                            }
                            Text(verbatim: choice.name).lineLimit(1)
                            Spacer()
                            if choice.item != nil { installedMark }
                        }.padding(.horizontal, 8).padding(.vertical, 4).contentShape(Rectangle())
                            .background(highlightedID == choice.id ? Color.accentColor.opacity(0.17) : .clear,
                                        in: RoundedRectangle(cornerRadius: 4))
                    }.buttonStyle(.plain)
                        .accessibilityAddTraits(highlightedID == choice.id ? .isSelected : [])
                }
            }
            .padding(4).background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 8))
            .shadow(color: .black.opacity(0.16), radius: 6, y: 2)
            .fixedSize(horizontal: false, vertical: true)
        }
    }

    @ViewBuilder private var marketPage: some View {
        if let market {
            let rows = visibleEntries
            let morePages = pageRequest != nil
            if rows.isEmpty && morePages {
                pageProgress
            } else if market.entries.isEmpty {
                marketNotice("暂无适用于此平台的应用", symbol: "folder.fill", detail: L10n.text("你可以将 .phk 安装包拖到这里。"))
            } else if rows.isEmpty {
                marketNotice("没有找到匹配的应用", symbol: "magnifyingglass", detail: L10n.text("试试其他应用名称、作者或关键词。"))
            } else {
                ScrollView {
                    LazyVStack(spacing: 0) {
                        ForEach(rows) { entry in
                            marketRow(entry).padding(.vertical, 12)
                                .onAppear {
                                    if rows.count == pageLimit, entry.id == rows.last?.id,
                                       morePages || market.entries.count > pageLimit {
                                        pageLimit += PluginMarket.pageSize
                                    }
                                }
                        }
                        if morePages && rows.count < pageLimit { pageProgress }
                    }.padding(.horizontal, 20)
                }.id(selectedResult ?? submittedSearch)
            }
        } else if let marketMessage {
            VStack(spacing: 12) {
                marketNotice("应用市场暂时不可用", symbol: "wifi.exclamationmark", detail: marketMessage)
                Button(L10n.text("重试")) { refreshID = UUID() }
            }
        } else {
            ProgressView(L10n.text("正在加载应用…")).controlSize(.small)
        }
    }

    @ViewBuilder private var pageProgress: some View {
        if pageFailed {
            HStack {
                Text(L10n.text("暂时无法加载更多应用")).foregroundStyle(.secondary)
                Button(L10n.text("重试")) { pageRetry = UUID() }
            }.padding(10)
        } else {
            ProgressView().controlSize(.small).padding(10).accessibilityLabel(L10n.text("正在加载应用…"))
        }
    }

    private var installedMark: some View {
        Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
            .accessibilityLabel(L10n.text("已安装")).help(L10n.text("已安装"))
    }

    private func appInfo(name: String, summary: String, author: String, version: String, size: Int64) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(verbatim: name).font(.system(size: 13, weight: .semibold)).lineLimit(1)
            PluginSummaryView(text: summary)
            metadata(author: author, version: version, size: size)
        }.frame(maxWidth: .infinity, alignment: .leading)
    }

    private func marketNotice(_ title: String, symbol: String, detail: String) -> some View {
        VStack(spacing: 8) {
            if symbol == "folder.fill" {
                ZStack {
                    Image(systemName: "folder.fill").font(.system(size: 52)).rotationEffect(.degrees(-7))
                        .foregroundStyle(.blue.opacity(0.14)).offset(x: -4, y: -3)
                    Image(systemName: "folder.fill").font(.system(size: 50))
                        .foregroundStyle(.blue.opacity(0.44).gradient)
                }.accessibilityHidden(true).padding(.bottom, 8)
            } else {
                Image(systemName: symbol).font(.system(size: 32))
                    .foregroundStyle(.secondary).accessibilityHidden(true).padding(.bottom, 6)
            }
            Text(L10n.text(title)).font(.headline)
            Text(detail).font(.callout).foregroundStyle(.secondary).multilineTextAlignment(.center)
        }.padding(.horizontal, 24)
    }

    private func marketRow(_ entry: MarketEntry) -> some View {
        let old = manager.store.items.first { $0.id == entry.id }?.package.manifest.build
        let action = entry.state(installed: old, host: PluginMarket.hostBuild)
        let title: String
        switch action {
        case .install: title = "安装"
        case .installed: title = "已安装"
        case .update: title = "更新"
        case .incompatible: title = "需更新快乐马"
        }
        return HStack(spacing: 12) {
            MarketGlyph(entry: entry, source: source, size: 38)
            appInfo(name: entry.localized(entry.name), summary: entry.localized(entry.summary),
                    author: entry.authorName ?? L10n.text("快乐马官方"), version: entry.displayVersion, size: entry.size)
            Group {
                if let operation, operation.id == entry.id {
                    installationStatus(operation.title)
                } else if action == .installed {
                    HStack(spacing: 4) {
                        installedMark.accessibilityHidden(true)
                        Text(L10n.text(title)).foregroundStyle(.secondary)
                    }.font(.caption)
                } else {
                    Button(L10n.text(title)) {
                        confirmMarketInstall(entry)
                    }.controlSize(.small).buttonStyle(.bordered).tint(.accentColor)
                        .disabled(!canReceiveDrop || action == .incompatible || manager.store.loadFailed)
                }
            }.frame(width: 104, alignment: .trailing)
        }
    }

    @ViewBuilder private func installationStatus(_ title: String) -> some View {
        if let progress = manager.downloadProgress {
            ProgressView(progress)
                .progressViewStyle(MarketDownloadStyle(total: progress.totalUnitCount))
                .controlSize(.small).frame(width: 104)
                .id(ObjectIdentifier(progress))
        } else {
            HStack(spacing: 5) {
                ProgressView().controlSize(.mini).accessibilityHidden(true)
                Text(manager.verifyingPackage ? L10n.text("正在校验…") : title)
            }.font(.caption).foregroundStyle(.secondary)
        }
    }

    private func confirmMarketInstall(_ entry: MarketEntry) {
        // Only legacy official listings can omit both the runtime and the author key.
        let action = entry.action ?? (entry.authorKey == nil ? nil : "web.offline")
        confirmInstall(id: entry.id, name: entry.localized(entry.name), summary: entry.localized(entry.summary),
                       author: entry.authorName ?? L10n.text("快乐马官方"), access: installAccess(for: action)) {
            try await manager.installFromMarket(entry, directory: source.store)
            source = RepositorySource.preferred
        }
    }

    private func installAccess(for action: String?, permissions: [String]? = nil) -> String {
        switch action {
        case "native.window": return "原生应用以当前用户权限运行，可以访问文件和网络。请确认信任此作者。"
        case "application.window": return "在本机读取所选文件并导出结果。"
        case "power.preventIdleSleep", "process.toggle": return "开启菜单开关时，防止 Mac 因空闲而休眠或熄屏。"
        case "native.toggle":
            guard let permissions else {
                // The signed market entry describes the runtime, but omits individual permissions.
                return "此应用在受限进程中运行。如果需要保持唤醒，打开菜单开关即可启用。"
            }
            return permissions.contains("power.assertions")
                ? "打开菜单开关后，此应用可以让 Mac 保持唤醒。"
                : "此应用包含作者的原生程序，在受限进程中运行。"
        case "web.offline": return "此应用无需额外授权。"
        default: return "需要使用受控功能时，快乐马会请求授权。"
        }
    }

    @MainActor
    private func startInstallation(id: String, name: String, perform install: @escaping @MainActor () async throws -> Void) {
        guard operation == nil, !manager.installing, allowInstallation() else { return }
        let updating = manager.store.items.contains { $0.id == id }
        operation = (id, name, L10n.text(updating ? "正在更新…" : "正在安装…"))
        let visibleUntil = ContinuousClock.now + .milliseconds(350)
        Task { @MainActor in
            defer { operation = nil }
            do {
                try await install()
                // Even a small local package should give the click visible feedback.
                try? await Task.sleep(until: visibleUntil, clock: .continuous)
            } catch {
                failure = error.localizedDescription
            }
        }
    }

    private func metadata(author: String, version: String, size: Int64) -> some View {
        let packageSize = ByteCountFormatter.string(fromByteCount: size, countStyle: .file)
        return HStack(spacing: 9) {
            Text(verbatim: author).lineLimit(1)
            Text(verbatim: packageSize).fixedSize()
            Text(verbatim: version).lineLimit(1)
        }
            .font(.caption).foregroundStyle(.secondary)
    }

    private func choosePackage() {
        guard allowInstallation() else { return }
        let picker = NSOpenPanel()
        picker.allowedContentTypes = [UTType(filenameExtension: "hhplugin") ?? .data, UTType(filenameExtension: "phk") ?? .data]
        picker.allowsMultipleSelection = false
        guard picker.runModal() == .OK, let url = picker.url else { return }
        review { try PluginPackage.read(url) }
    }

    @discardableResult
    private func review(_ readPackage: () throws -> PluginPackage) -> Bool {
        do {
            let package = try readPackage()
            try manager.store.validateInstall(package)
            let manifest = package.manifest
            confirmInstall(id: package.id, name: manifest.displayName, summary: manifest.displaySummary,
                           author: package.authorName(officialKey: manager.store.officialKey),
                           access: installAccess(for: manifest.action, permissions: manifest.permissions)) {
                try await manager.installFromPanel(package)
            }
            return true
        } catch {
            failure = error.localizedDescription
            return false
        }
    }

    private func perform(_ action: () throws -> Void) {
        do { try action() } catch { failure = error.localizedDescription }
    }
}

struct MarketDownloadStyle: ProgressViewStyle {
    let total: Int64

    static func amount(received: Int64, total: Int64, locale: Locale = .current) -> String {
        let scale: Double
        let unit: String
        switch total {
        case 1_000_000_000...: (scale, unit) = (1_000_000_000, "GB")
        case 1_000_000...: (scale, unit) = (1_000_000, "MB")
        case 1_000...: (scale, unit) = (1_000, "KB")
        default: (scale, unit) = (1, "B")
        }
        let format = FloatingPointFormatStyle<Double>.number.locale(locale)
            .grouping(.never).precision(.fractionLength(0...1))
        let done = (Double(received) / scale).formatted(format)
        let size = (Double(total) / scale).formatted(format)
        return "\(done) / \(size) \(unit)"
    }

    func makeBody(configuration: Configuration) -> some View {
        let fraction = configuration.fractionCompleted ?? 0
        let received = Int64((Double(total) * fraction).rounded())
        let amount = Self.amount(received: received, total: total)
        let percent = fraction.formatted(.percent.precision(.fractionLength(0)))
        return GeometryReader { bounds in
            Rectangle()
                .fill(Color.accentColor.opacity(0.28))
                .frame(width: bounds.size.width * fraction)
        }
        .frame(height: 22)
        .background(.primary.opacity(0.08))
        .clipShape(RoundedRectangle(cornerRadius: 6))
        .overlay {
            Text(verbatim: amount)
                .font(.caption.weight(.medium)).monospacedDigit().foregroundStyle(.primary)
                .lineLimit(1).minimumScaleFactor(0.85).padding(.horizontal, 3)
        }
        .help(Text(verbatim: percent))
        .accessibilityRepresentation {
            ProgressView(value: fraction) { Text(L10n.text("下载进度")) }
                .progressViewStyle(.linear)
                .accessibilityValue(Text(verbatim: "\(amount), \(percent)"))
        }
    }
}

// Let the field editor handle IME composition and standard text editing first.
private struct MarketSearchField: NSViewRepresentable {
    let text: String
    let focusRequest: Int
    let edit: (String) -> Void
    let command: (Selector) -> Bool
    let endEditing: () -> Void

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeNSView(context: Context) -> NSSearchField {
        let field = NSSearchField()
        field.placeholderString = L10n.text("搜索应用")
        field.setAccessibilityLabel(field.placeholderString)
        field.delegate = context.coordinator
        field.target = context.coordinator
        field.action = #selector(Coordinator.searchAction(_:))
        field.sendsSearchStringImmediately = true
        return field
    }

    func updateNSView(_ field: NSSearchField, context: Context) {
        let requestFocus = context.coordinator.parent.focusRequest != focusRequest
        context.coordinator.parent = self
        if field.stringValue != text, (field.currentEditor() as? NSTextView)?.hasMarkedText() != true {
            field.stringValue = text
        }
        if requestFocus { field.selectText(nil) }
    }

    final class Coordinator: NSObject, NSSearchFieldDelegate {
        var parent: MarketSearchField
        init(_ parent: MarketSearchField) { self.parent = parent }

        @objc func searchAction(_ field: NSSearchField) {
            // The native clear button also sends a target/action.
            if field.stringValue != parent.text { parent.edit(field.stringValue) }
        }
        func controlTextDidChange(_ notification: Notification) {
            if let field = notification.object as? NSSearchField { parent.edit(field.stringValue) }
        }
        func controlTextDidEndEditing(_ notification: Notification) { parent.endEditing() }
        func control(_ control: NSControl, textView: NSTextView, doCommandBy selector: Selector) -> Bool {
            !textView.hasMarkedText() && parent.command(selector)
        }
    }
}

struct PluginIcon<DefaultIcon: View>: View {
    let package: PluginPackage
    let size: CGFloat
    @ViewBuilder let defaultIcon: () -> DefaultIcon

    var body: some View {
        if let image = package.iconImage {
            Image(decorative: image, scale: 1).renderingMode(.original)
                .resizable().scaledToFit().frame(width: size, height: size)
                .clipShape(RoundedRectangle(cornerRadius: size / 5)).accessibilityHidden(true)
        } else {
            defaultIcon()
        }
    }
}

private struct PluginGlyph: View {
    let package: PluginPackage

    var body: some View {
        let isWindow = package.manifest.opensWindow
        let tint: Color = isWindow ? .blue : .indigo
        PluginIcon(package: package, size: 38) {
            Image(systemName: isWindow ? "doc.text" : "moon.zzz.fill")
                .font(.system(size: 18, weight: .medium)).foregroundStyle(tint)
                .frame(width: 38, height: 38)
                .background(tint.opacity(0.12), in: RoundedRectangle(cornerRadius: 9))
                .accessibilityHidden(true)
        }
    }
}

private struct MarketGlyph: View {
    let entry: MarketEntry
    let source: RepositorySource
    let size: CGFloat

    private var fallback: (String, Color) {
        switch entry.category {
        case "social": return ("bubble.left.and.bubble.right", .teal)
        case "creative": return ("paintpalette", .purple)
        case "entertainment": return ("play.rectangle", .orange)
        case "productivity": return ("checklist", .indigo)
        case "tools": return ("wrench.and.screwdriver", .blue)
        default:
            if entry.action == "native.window" || entry.id == PluginManifest.pdfID { return ("doc.text", .blue) }
            if entry.action == "native.toggle" || entry.id == PluginManifest.keepAwakeID { return ("moon.zzz.fill", .indigo) }
            return ("square.grid.2x2", .teal)
        }
    }

    var body: some View {
        AsyncImage(url: entry.iconURL(source: source)) { phase in
            if let image = phase.image {
                image.resizable().scaledToFit()
            } else {
                Image(systemName: fallback.0).font(.system(size: size * 0.48, weight: .medium))
                    .foregroundStyle(fallback.1).frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(fallback.1.opacity(0.12))
            }
        }
        .frame(width: size, height: size).clipShape(RoundedRectangle(cornerRadius: size / 4))
        .accessibilityHidden(true)
    }
}

struct PluginSummaryView: View {
    let text: String
    @LocalState private var expanded = false

    var body: some View {
        let excerpt = text.components(separatedBy: .newlines).joined(separator: " ")
        ViewThatFits(in: .horizontal) {
            Text(verbatim: excerpt).lineLimit(1).fixedSize()
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text(verbatim: excerpt).lineLimit(1).truncationMode(.tail)
                Button(L10n.text("更多")) { expanded = true }
                    .buttonStyle(.link).fixedSize()
                    .popover(isPresented: $expanded) {
                        Text(verbatim: text).textSelection(.enabled)
                            .fixedSize(horizontal: false, vertical: true)
                            .padding(14).frame(width: 320, alignment: .leading)
                    }
            }
        }
        .font(.system(size: 12)).foregroundStyle(.secondary)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

private struct PluginPermissionsView: View {
    @Environment(\.dismiss) private var dismiss
    let manager: PluginManager
    let id: String
    @LocalState private var error: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            if let item = manager.store.items.first(where: { $0.id == id }) {
                HStack(spacing: 10) {
                    PluginGlyph(package: item.package)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(verbatim: item.package.manifest.displayName).font(.headline)
                        Text(L10n.text("插件权限")).font(.callout).foregroundStyle(.secondary)
                    }
                }
                Divider()
                if item.requestedAccess.isEmpty {
                    Text(L10n.text("此应用无需额外授权。"))
                        .foregroundStyle(.secondary)
                }
                ForEach(item.requestedAccess, id: \.self) { access in
                    let title = L10n.text(access == .native ? "运行原生应用" : access == .files ? "处理所选文件" : "控制空闲休眠")
                    let purpose = L10n.text(access == .native ? "原生应用以当前用户权限运行，可以访问文件和网络。请确认信任此作者。" : access == .files ? "在本机读取所选文件并导出结果。" : "开启菜单开关时，防止 Mac 因空闲而休眠或熄屏。")
                    HStack(spacing: 12) {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(title)
                            Text(purpose).font(.callout).foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }.frame(maxWidth: .infinity, alignment: .leading)
                        HappyHorseSwitch(title: title, isOn: Binding(get: { item.allows(access) }, set: { value in
                            do {
                                switch access {
                                case .native, .files: try manager.setFileAccess(id, value)
                                case .power: try manager.setPowerAllowed(id, value)
                                }
                                error = nil
                            } catch let failure { error = failure.localizedDescription }
                        })).accessibilityHint(purpose)
                    }
                }
            }
            if let error { Text(error).font(.callout).foregroundStyle(.red) }
            HStack {
                Spacer()
                Button(L10n.text("完成")) { dismiss() }.keyboardShortcut(.defaultAction)
            }
        }.padding(20).frame(width: 390)
    }
}

struct HappyHorseSwitch: View {
    let title: String
    @Binding var isOn: Bool
    private static let scale: CGFloat = {
        let size = NSSwitch().intrinsicContentSize
        return min(1, 36 / size.width, 16 / size.height)
    }()

    var body: some View {
        Toggle(title, isOn: $isOn)
            .labelsHidden().toggleStyle(.switch).controlSize(.small)
            .fixedSize().scaleEffect(Self.scale).frame(width: 36, height: 24)
    }
}
