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
    private var launching: Set<String> = []
    private(set) var installingID: String?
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
        webWindows[id] != nil || launching.contains(id) || !NSRunningApplication.runningApplications(withBundleIdentifier: "local.niuma.plugin." + id).isEmpty
    }

    @MainActor
    func openApplication(_ id: String) async throws {
        guard let item = store.items.first(where: { $0.id == id &&  $0.enabled && $0.package.manifest.opensWindow }) else { throw PluginError.storage }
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
        // A warm reopen may need activation to restore a hidden or minimized window.
        config.activates = !launched.isEmpty
        let app = try await NSWorkspace.shared.openApplication(at: url, configuration: config)
        let deadline = ContinuousClock.now.advanced(by: .seconds(20))
        while !Self.hasVisibleWindow(pid: app.processIdentifier) {
            guard !app.isTerminated else { throw PluginError.launchFailed }
            guard ContinuousClock.now < deadline else { throw PluginError.launchTimeout }
            try await Task.sleep(for: .milliseconds(120))
        }
        app.activate(options: [])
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
        guard !item.requestedAccess.contains(.power) || item.powerAllowed else { throw PluginError.permission }
        if active(id) || starting(id) { return }
        // Legacy descriptors use the independently installed official worker.
        guard let code = item.package.manifest.program ?? sample?.manifest.program else { throw MarketError.legacyWorker }
        let scope: PluginWorker.Scope = item.package.manifest.format == 5
            ? .author(power: item.requestedAccess.contains(.power) && item.powerAllowed) : .reviewed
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
        if package.manifest.opensWindow && windowIsOpen(package.id) { throw PluginError.windowOpen }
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
        if windowIsOpen(entry.id) { throw PluginError.windowOpen }
        if active(entry.id) || starting(entry.id) { throw PluginError.active }
        installingID = entry.id
        defer { installingID = nil }
        let key = store.officialKey
        let downloaded: URL?
        if directory.isFileURL { downloaded = nil }
        else { downloaded = try await PluginMarket.download(entry.filename, from: directory, limit: entry.size, session: session) }
        defer { if let downloaded { try? FileManager.default.removeItem(at: downloaded) } }
        let package = try await Task.detached(priority: .userInitiated) {
            if let downloaded { return try entry.verifiedPackage(at: downloaded, publisher: key) }
            return try entry.package(in: directory, publisher: key)
        }.value
        try await commitFromPanel(package)
    }

    @MainActor
    private func commitFromPanel(_ package: PluginPackage) async throws {
        guard package.manifest.isWindow else { try install(package); return }
        try store.validateInstall(package)
        if windowIsOpen(package.id) { throw PluginError.windowOpen }
        let destination = store.applicationURL(package)
        let stage = try await Task.detached(priority: .userInitiated) {
            try package.stageApplication(beside: destination)
        }.value
        defer { try? FileManager.default.removeItem(at: stage) }
        guard !windowIsOpen(package.id) else { throw PluginError.windowOpen }
        try store.install(package, stagedApplication: stage)
    }

    func enable(_ id: String, on: Bool) throws {
        if !on && windowIsOpen(id) { throw PluginError.windowOpen }
        if !on { stopWorker(id) }
        try store.setEnabled(id, on)
    }

    func remove(_ id: String) throws {
        if windowIsOpen(id) { throw PluginError.windowOpen }
        stopWorker(id)
        try store.remove(id)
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
    @LocalState private var uninstallItem: InstalledPlugin?
    @LocalState private var failure: String?

    @LocalState private var operation: (id: String, title: String)?
    @LocalState private var dropTargeted = false
    @LocalState private var permissionItem: InstalledPlugin?
    @LocalState private var market: PluginMarket?
    @LocalState private var marketMessage: String?
    @LocalState private var refreshID = UUID()

    @LocalState private var searchText = ""
    @LocalState private var submittedSearch = ""
    @LocalState private var selectedResult: String?
    @LocalState private var editingSearch = false
    @FocusState private var searchFocused: Bool

    private var visibleEntries: [MarketEntry] {
        (market?.entries ?? []).filter { entry in
            if let selectedResult { return entry.id == selectedResult }
            return entry.matches(submittedSearch)
        }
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
            install: { startInstallation(id: id, perform: install) }
        )
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Picker(L10n.text("应用管理"), selection: $tab) {
                    Text(L10n.text("应用市场")).tag(0)
                    Text(L10n.text("已安装")).tag(1)
                }.pickerStyle(.segmented).labelsHidden().fixedSize()
                Spacer()
                Button(action: choosePackage) {
                    Label(L10n.text("从文件安装…"), systemImage: "square.and.arrow.down")
                }.help(L10n.text("也可以将 .phk 文件拖到此页安装。"))
            }
            .padding(.horizontal, 20)
            .padding(.top, 6)
            .padding(.bottom, 10)
            if tab == 0 {
                searchField
                    .padding(.horizontal, 20).padding(.bottom, 6)
            }
            Group {
                if tab == 0 {
                    marketPage
                } else {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 0) { installedPage }
                            .padding(.horizontal, 20)
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .overlay(alignment: .topLeading) {
                if tab == 0, let market, searchFocused && editingSearch {
                    searchSuggestions(market.entries).padding(.horizontal, 20)
                }
            }
            let showProgress = operation != nil && (tab != 0 || !visibleEntries.contains { $0.id == operation?.id })
            if showProgress, let operation {
                HStack {
                    ProgressView().controlSize(.small)
                    Text(operation.title).foregroundStyle(.secondary)
                    Spacer()
                }.controlSize(.small).padding(.horizontal, 20).padding(.vertical, 10)
            }
        }
        .task(id: refreshID) { await loadMarket() }
        .onChange(of: tab) { editingSearch = false }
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
        .disabled(operation != nil || manager.installing)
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
                HStack {
                    Spacer()
                    Button(L10n.text("卸载"), role: .destructive) {
                        uninstallItem = nil
                        perform { try manager.remove(item.id) }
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
        ForEach(manager.store.items) { item in
            HStack(spacing: 12) {
                PluginGlyph(package: item.package)
                VStack(alignment: .leading, spacing: 4) {
                    Text(verbatim: item.package.manifest.displayName).font(.headline)
                    metadata(author: item.package.authorName(officialKey: manager.store.officialKey),
                             version: String(item.package.manifest.build), size: item.package.packageSize)
                    if item.package.publisher != manager.store.officialKey {
                        Text(L10n.text(item.package.manifest.isPHK ? "独立作者签名" : "个人分享，未经市场审核")).font(.caption).foregroundStyle(.secondary)
                    }
                }
                Spacer(minLength: 6)
                Button(L10n.text("查看授权")) { permissionItem = item }
                HappyHorseSwitch(title: L10n.text("启用插件"), isOn: Binding(get: { item.enabled }, set: { on in
                    perform { try manager.enable(item.id, on: on) }
                })).help(L10n.text("启用插件"))
                Menu {
                    Button(L10n.text("卸载"), role: .destructive) { uninstallItem = item }
                } label: {
                    Image(systemName: "ellipsis.circle")
                }.menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
                    .accessibilityLabel(L10n.text("更多操作")).help(L10n.text("更多操作"))
            }.controlSize(.small).padding(.vertical, 14)
        }
    }

    @MainActor
    private func loadMarket() async {
        market = nil
        marketMessage = nil
        do {
            let result = try await PluginMarket.fetch(directory: PluginMarket.storeDirectory, key: manager.store.officialKey)
            try Task.checkCancellation()
            market = result
        } catch {
            guard !Task.isCancelled else { return }
            if case MarketError.catalog = error {
                marketMessage = L10n.text("应用清单未通过校验，请稍后重试。")
            } else {
                marketMessage = L10n.text("无法获取 NiuMaStore 的应用列表，请检查网络连接后重试。")
            }
        }
    }

    private func submitSearch(_ entry: MarketEntry? = nil) {
        if let entry { searchText = entry.localized(entry.name) }
        submittedSearch = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        selectedResult = entry?.id
        editingSearch = false
        searchFocused = false
    }

    private var searchField: some View {
        HStack(spacing: 7) {
            Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
            TextField(L10n.text("搜索应用"), text: Binding(get: { searchText }, set: { value in
                searchText = value
                editingSearch = true
                if value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    submittedSearch = ""
                    selectedResult = nil
                }
            }))
            .textFieldStyle(.plain).focused($searchFocused)
            .onSubmit { submitSearch() }
            .onExitCommand { editingSearch = false }
            if !searchText.isEmpty {
                Button {
                    searchText = ""; submittedSearch = ""; selectedResult = nil
                    editingSearch = false; searchFocused = true
                } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary) }
                .buttonStyle(.plain).accessibilityLabel(L10n.text("清除搜索"))
            }
        }
        .padding(.horizontal, 9).padding(.vertical, 6)
        .background(.quaternary, in: RoundedRectangle(cornerRadius: 7))
    }

    @ViewBuilder private func searchSuggestions(_ entries: [MarketEntry]) -> some View {
        let suggestions = entries.filter { $0.matches(searchText) }.prefix(6)
        if !searchText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !suggestions.isEmpty {
            VStack(alignment: .leading, spacing: 0) {
                ForEach(suggestions) { entry in
                    Button { submitSearch(entry) } label: {
                        HStack {
                            MarketGlyph(entry: entry, size: 23)
                            Text(verbatim: entry.localized(entry.name)).lineLimit(1)
                            Spacer()
                        }.padding(.horizontal, 8).padding(.vertical, 4).contentShape(Rectangle())
                    }.buttonStyle(.plain)
                }
            }
            .padding(4).background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 8))
            .shadow(color: .black.opacity(0.16), radius: 6, y: 2)
            .fixedSize(horizontal: false, vertical: true)
        }
    }

    @ViewBuilder private var marketPage: some View {
        if let market {
            if market.entries.isEmpty {
                marketNotice("暂无适用于此平台的应用", symbol: "folder.fill", detail: L10n.text("你可以将 .phk 安装包拖到这里。"))
            } else if visibleEntries.isEmpty {
                marketNotice("没有找到匹配的应用", symbol: "magnifyingglass", detail: L10n.text("试试其他应用名称、作者或关键词。"))
            } else {
                ScrollView {
                    LazyVStack(spacing: 0) {
                        ForEach(visibleEntries) { entry in marketRow(entry).padding(.vertical, 12) }
                    }.padding(.horizontal, 20)
                }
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
            MarketGlyph(entry: entry, size: 38)
            VStack(alignment: .leading, spacing: 4) {
                Text(verbatim: entry.localized(entry.name)).font(.system(size: 13, weight: .semibold))
                PluginSummaryView(text: entry.localized(entry.summary))
                metadata(author: entry.authorName ?? L10n.text("快乐马官方"), version: entry.displayVersion, size: entry.size)
            }
            Spacer(minLength: 4)
            if let operation, operation.id == entry.id {
                Button(action: {}) {
                    HStack(spacing: 5) {
                        ProgressView().controlSize(.mini).accessibilityHidden(true)
                        Text(operation.title)
                    }
                }.controlSize(.small).buttonStyle(.bordered).fixedSize().disabled(true)
            } else if action == .installed {
                Label(L10n.text(title), systemImage: "checkmark").font(.caption).foregroundStyle(.secondary).fixedSize()
            } else {
                Button(L10n.text(title)) {
                    confirmMarketInstall(entry)
                }.controlSize(.small).buttonStyle(.borderedProminent).fixedSize()
                    .disabled(action == .incompatible || manager.store.loadFailed)
            }
        }
    }

    private func confirmMarketInstall(_ entry: MarketEntry) {
        // Only legacy official listings can omit both the runtime and the author key.
        let action = entry.action ?? (entry.authorKey == nil ? nil : "web.offline")
        confirmInstall(id: entry.id, name: entry.localized(entry.name), summary: entry.localized(entry.summary),
                       author: entry.authorName ?? L10n.text("快乐马官方"), access: installAccess(for: action)) {
            try await manager.installFromMarket(entry, directory: PluginMarket.storeDirectory)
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
                return "此应用在受限进程中运行。如需控制空闲休眠，会在开启开关时请求授权。"
            }
            return permissions.contains("power.assertions")
                ? "此应用包含作者的原生程序，开启时会申请控制空闲休眠。"
                : "此应用包含作者的原生程序，在受限进程中运行。"
        case "web.offline": return "此应用无需额外授权。"
        default: return "需要使用受控功能时，快乐马会请求授权。"
        }
    }

    @MainActor
    private func startInstallation(id: String, perform install: @escaping @MainActor () async throws -> Void) {
        guard operation == nil, !manager.installing, allowInstallation() else { return }
        let updating = manager.store.items.contains { $0.id == id }
        operation = (id, L10n.text(updating ? "正在更新…" : "正在安装…"))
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
        PluginIcon(package: package, size: 36) {
            Image(systemName: isWindow ? "doc.text" : "moon.zzz.fill")
                .font(.system(size: 18, weight: .medium)).foregroundStyle(tint)
                .frame(width: 36, height: 36)
                .background(tint.opacity(0.12), in: RoundedRectangle(cornerRadius: 9))
                .accessibilityHidden(true)
        }
    }
}

private struct MarketGlyph: View {
    let entry: MarketEntry
    let size: CGFloat

    private var fallback: (String, Color) {
        switch entry.category {
        case "social": return ("bubble.left.and.bubble.right", .teal)
        case "creative": return ("paintpalette", .purple)
        case "entertainment": return ("play.rectangle", .orange)
        case "productivity": return ("checklist", .indigo)
        case "tools": return ("wrench.and.screwdriver", .blue)
        default:
            if entry.id == PluginManifest.pdfID { return ("doc.text", .blue) }
            if entry.id == PluginManifest.keepAwakeID { return ("moon.zzz", .indigo) }
            return ("square.grid.2x2", .teal)
        }
    }

    var body: some View {
        AsyncImage(url: entry.iconURL) { phase in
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
