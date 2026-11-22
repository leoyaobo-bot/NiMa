import AppKit
import SwiftUI
import UniformTypeIdentifiers
import Observation

@Observable
final class PluginManager {
    static let samplePublisher = Data(base64Encoded: "SekaDkqLEn9i4PZkMQddcQ2+TcsC36JLuSyz0DKQkUY=")!
    private let offlinePackages: [PluginPackage]
    var sample: PluginPackage? {
        let installed = store.items.first { $0.id == PluginManifest.keepAwakeID }?.package
        if let installed, installed.manifest.program != nil { return installed }
        return offlinePackages.first { $0.id == PluginManifest.keepAwakeID }
    }
    private var launching: Set<String> = []
    private(set) var installingID: String?
    var installing: Bool { installingID != nil }
    let store: PluginStore
    private var running: [String: PluginWorker] = [:]

    init(directory: URL = URL.applicationSupportDirectory.appending(path: "local.niuma.prototype/Plugins"),
         sampleURL: URL? = Bundle.main.bundleURL.deletingLastPathComponent().appendingPathComponent("KeepAwake.hhplugin"),
         windowURL: URL? = Bundle.main.bundleURL.deletingLastPathComponent().appendingPathComponent("PDFConversion.hhplugin")) {
        offlinePackages = [sampleURL, windowURL].compactMap { $0 }.compactMap { try? PluginPackage.read($0) }
            .filter { $0.publisher == Self.samplePublisher }
        store = PluginStore(directory: directory, officialKey: Self.samplePublisher)
    }

    private func windowIsOpen(_ id: String) -> Bool {
        launching.contains(id) || !NSRunningApplication.runningApplications(withBundleIdentifier: "local.niuma.plugin." + id).isEmpty
    }

    @MainActor
    func openApplication(_ id: String) async throws {
        guard let item = store.items.first(where: { $0.id == id && $0.enabled && $0.package.manifest.isWindow }) else { throw PluginError.storage }
        guard item.filesAllowed else { throw PluginError.fileAccess }
        guard launching.insert(id).inserted else { return }
        defer { launching.remove(id) }
        let url = try store.verifiedApplication(for: item.package)
        let launched = NSRunningApplication.runningApplications(withBundleIdentifier: "local.niuma.plugin." + id)
        if launched.contains(where: { $0.bundleURL?.resolvingSymlinksInPath().path != url.resolvingSymlinksInPath().path }) {
            throw PluginError.windowOpen
        }
        let config = NSWorkspace.OpenConfiguration()
        config.activates = true
        _ = try await NSWorkspace.shared.openApplication(at: url, configuration: config)
    }

    func setFileAccess(_ id: String, _ allowed: Bool) throws {
        if !allowed && windowIsOpen(id) { throw PluginError.windowOpen }
        try store.setFileAccess(id, allowed)
    }

    func active(_ id: String) -> Bool { running[id]?.isRunning == true }

    func toggle(_ id: String, on: Bool) throws {
        guard let item = store.items.first(where: { $0.id == id && $0.enabled }) else { throw PluginError.storage }
        if !on {
            running.removeValue(forKey: id)?.stop()
            return
        }
        guard item.powerAllowed else { throw PluginError.permission }
        if active(id) { return }
        // Format 1 names the original action. Its compatibility provider is the bundled signed plugin.
        guard let code = item.package.manifest.program ?? sample?.manifest.program else { throw PluginError.worker }
        running[id] = try PluginWorker(program: code) { [weak self] ended in
            if self?.running[id] === ended { self?.running.removeValue(forKey: id) }
        }
    }

    func setPowerAllowed(_ id: String, _ allowed: Bool) throws {
        if !allowed && active(id) { try toggle(id, on: false) }
        try store.setPowerAllowed(id, allowed)
    }

    func workerPID(_ id: String) -> Int32? { running[id]?.pid }

    func install(_ package: PluginPackage) throws {
        if package.manifest.isWindow && windowIsOpen(package.id) { throw PluginError.windowOpen }
        guard !active(package.id) else { throw PluginError.active }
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
    func installFromMarket(_ entry: MarketEntry, directory: URL, hostBuild: Int = PluginMarket.hostBuild) async throws {
        guard !installing else { throw PluginError.changed }
        let installed = store.items.first { $0.id == entry.id }?.package.manifest.build
        switch entry.state(installed: installed, host: hostBuild) {
        case .incompatible: throw MarketError.incompatible
        case .installed: throw PluginError.version
        case .install, .update: break
        }
        if windowIsOpen(entry.id) { throw PluginError.windowOpen }
        if active(entry.id) { throw PluginError.active }
        installingID = entry.id
        defer { installingID = nil }
        let key = store.officialKey
        let package = try await Task.detached(priority: .userInitiated) {
            try entry.package(in: directory, publisher: key)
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
        if !on && active(id) { try toggle(id, on: false) }
        try store.setEnabled(id, on)
    }

    func remove(_ id: String) throws {
        if windowIsOpen(id) { throw PluginError.windowOpen }
        if active(id) { try toggle(id, on: false) }
        try store.remove(id)
    }

    func stopAll() {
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
    @Environment(\.openWindow) private var openWindow
    let manager: PluginManager
    @LocalState private var pending: PluginPackage?
    @LocalState private var failure: String?

    @LocalState private var operation: (id: String, title: String)?
    @LocalState private var permissionItem: InstalledPlugin?
    @LocalState private var tab = 0
    @LocalState private var market: PluginMarket?
    @LocalState private var marketMessage: String?
    @AppStorage("pluginMarketDirectory") private var selectedDirectory = ""

    private var updatingPending: Bool {
        guard let pending else { return false }
        return manager.store.items.contains { $0.id == pending.id }
    }

    private var confirmationTitle: String {
        guard let pending else { return "" }
        return L10n.text(updatingPending ? "确认更新%@？" : "确认安装%@？", pending.manifest.displayName)
    }

    private var directory: URL {
        selectedDirectory.isEmpty ? Bundle.main.bundleURL.deletingLastPathComponent() : URL(fileURLWithPath: selectedDirectory, isDirectory: true)
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Picker(L10n.text("插件管理"), selection: $tab) {
                    Text(L10n.text("插件市场")).tag(0)
                    Text(L10n.text("已安装")).tag(1)
                }.pickerStyle(.segmented).labelsHidden().fixedSize()
                Spacer()
                Button(action: choosePackage) {
                    Label(L10n.text("从文件安装…"), systemImage: "square.and.arrow.down")
                }
            }.padding(.horizontal, 20).padding(.vertical, 14)
            Divider()
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    if tab == 0 { marketPage } else { installedPage }
                }
                .padding(.horizontal, 14)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(.background, in: RoundedRectangle(cornerRadius: 10))
                .overlay {
                    RoundedRectangle(cornerRadius: 10).strokeBorder(.primary.opacity(0.08)).allowsHitTesting(false)
                }
                .padding(16)
            }.frame(maxWidth: .infinity, maxHeight: .infinity)
            Divider()
            HStack {
                if let operation, tab != 0 || market?.entries.contains(where: { $0.id == operation.id }) != true {
                    ProgressView().controlSize(.small)
                    Text(operation.title).foregroundStyle(.secondary)
                }
                if tab == 0 {
                    Label(L10n.text("本地市场"), systemImage: "folder").foregroundStyle(.secondary)
                    Spacer()
                    Button(L10n.text("选择市场目录…"), action: chooseDirectory)
                    Button(L10n.text("检查更新")) { loadMarket(directory) }
                } else {
                    Spacer()
                    Button(L10n.text("制作示例…")) { openWindow(id: "plugin-author") }.disabled(manager.sample == nil)
                }
            }.controlSize(.small).padding(.horizontal, 20).padding(.vertical, 10)
        }
        .background(Color(nsColor: .windowBackgroundColor))
        .onAppear { loadMarket(directory) }
        .onChange(of: tab) { _, newValue in if newValue == 0 { loadMarket(directory) } }
        .disabled(operation != nil || manager.installing)
        .frame(minWidth: 520, minHeight: 300)
        .sheet(item: $permissionItem) { item in
            PluginPermissionsView(manager: manager, id: item.id)
        }
        .alert(confirmationTitle, isPresented: Binding(get: { pending != nil }, set: { if !$0 { pending = nil } }),
               presenting: pending) { package in
            Button(L10n.text(updatingPending ? "更新" : "安装")) {
                startInstallation(id: package.id) { try await manager.installFromPanel(package) }
            }
            Button(L10n.text("取消"), role: .cancel) { }
        } message: { package in
            Text(verbatim: package.manifest.displaySummary)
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
            if item.id != manager.store.items.first?.id { Divider() }
            HStack(spacing: 12) {
                PluginGlyph(isWindow: item.package.manifest.isWindow)
                VStack(alignment: .leading, spacing: 4) {
                    Text(verbatim: item.package.manifest.displayName).font(.headline)
                    metadata(author: item.package.authorName(officialKey: manager.store.officialKey),
                             build: item.package.manifest.build, size: item.package.packageSize)
                    if item.package.publisher != manager.store.officialKey {
                        Text(L10n.text("个人分享，未经市场审核")).font(.caption).foregroundStyle(.secondary)
                    }
                }
                Spacer(minLength: 6)
                Button(L10n.text("查看授权")) { permissionItem = item }
                HappyHorseSwitch(title: L10n.text("启用插件"), isOn: Binding(get: { item.enabled }, set: { on in
                    perform { try manager.enable(item.id, on: on) }
                })).help(L10n.text("启用插件"))
                Menu {
                    Button(L10n.text("卸载"), role: .destructive) { perform { try manager.remove(item.id) } }
                } label: {
                    Image(systemName: "ellipsis.circle")
                }.menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
                    .accessibilityLabel(L10n.text("更多操作")).help(L10n.text("更多操作"))
            }.controlSize(.small).padding(.vertical, 14)
        }
    }

    @ViewBuilder private var marketPage: some View {
        if let market {
            ForEach(market.entries) { entry in
                if entry.id != market.entries.first?.id { Divider() }
                marketRow(entry).padding(.vertical, 14)
            }
        }
        if let marketMessage { Text(marketMessage).foregroundStyle(.secondary).padding(.vertical) }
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
            PluginGlyph(isWindow: entry.id == PluginManifest.pdfID)
            VStack(alignment: .leading, spacing: 4) {
                Text(entry.localized(entry.name)).font(.headline)
                PluginSummaryView(text: entry.localized(entry.summary))
                metadata(author: L10n.text("快乐马官方"), build: entry.build, size: entry.size)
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
                    let source = directory
                    startInstallation(id: entry.id) { try await manager.installFromMarket(entry, directory: source) }
                }.controlSize(.small).buttonStyle(.borderedProminent).fixedSize()
                    .disabled(action == .incompatible || manager.store.loadFailed)
            }
        }
    }

    @MainActor
    private func startInstallation(id: String, perform install: @escaping @MainActor () async throws -> Void) {
        guard operation == nil, !manager.installing else { return }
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

    private func loadMarket(_ url: URL) {
        do {
            market = try PluginMarket.load(directory: url, key: manager.store.officialKey)
            marketMessage = nil
        } catch {
            market = nil
            marketMessage = error.localizedDescription
        }
    }

    private func chooseDirectory() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        guard panel.runModal() == .OK, let url = panel.url else { return }
        perform {
            let verified = try PluginMarket.load(directory: url, key: manager.store.officialKey)
            selectedDirectory = url.path
            market = verified
            marketMessage = nil
        }
    }

    private func metadata(author: String, build: Int, size: Int64) -> some View {
        let packageSize = ByteCountFormatter.string(fromByteCount: size, countStyle: .file)
        return Text(verbatim: [author, L10n.text("版本 %d", build), packageSize].joined(separator: " · "))
            .font(.caption).foregroundStyle(.secondary)
    }

    private func choosePackage() {
        let picker = NSOpenPanel()
        picker.allowedContentTypes = [UTType(filenameExtension: "hhplugin") ?? .data]
        picker.allowsMultipleSelection = false
        guard picker.runModal() == .OK, let url = picker.url else { return }
        perform { review(try PluginPackage.read(url)) }
    }

    private func review(_ package: PluginPackage) {
        perform {
            try manager.store.validateInstall(package)
            pending = package
        }
    }

    private func perform(_ action: () throws -> Void) {
        do { try action() } catch { failure = error.localizedDescription }
    }
}

private struct PluginGlyph: View {
    let isWindow: Bool

    var body: some View {
        let tint: Color = isWindow ? .blue : .indigo
        Image(systemName: isWindow ? "doc.text" : "moon.zzz.fill")
            .font(.system(size: 18, weight: .medium)).foregroundStyle(tint)
            .frame(width: 36, height: 36)
            .background(tint.opacity(0.12), in: RoundedRectangle(cornerRadius: 9))
            .accessibilityHidden(true)
    }
}

struct PluginSummaryView: View {
    let text: String
    @LocalState private var expanded = false

    var body: some View {
        ViewThatFits(in: .horizontal) {
            Text(verbatim: text).fixedSize()
            VStack(alignment: .leading, spacing: 3) {
                if expanded {
                    Text(verbatim: text).fixedSize(horizontal: false, vertical: true)
                    disclosure
                } else {
                    HStack(alignment: .firstTextBaseline, spacing: 3) {
                        Text(verbatim: text).lineLimit(1).truncationMode(.tail)
                        disclosure
                    }
                }
            }
        }
        .font(.callout).foregroundStyle(.secondary)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var disclosure: some View {
        Button(L10n.text(expanded ? "收起" : "更多")) { expanded.toggle() }
            .buttonStyle(.link).foregroundStyle(Color.accentColor).fixedSize()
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
                    PluginGlyph(isWindow: item.package.manifest.isWindow)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(verbatim: item.package.manifest.displayName).font(.headline)
                        Text(L10n.text("插件权限")).font(.callout).foregroundStyle(.secondary)
                    }
                }
                Divider()
                ForEach(item.requestedAccess, id: \.self) { access in
                    let title = L10n.text(access == .files ? "处理所选文件" : "控制空闲休眠")
                    let purpose = L10n.text(access == .files ? "在本机读取所选文件并导出结果。" : "开启菜单开关时，防止 Mac 因空闲而休眠或熄屏。")
                    HStack(spacing: 12) {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(title)
                            Text(purpose).font(.callout).foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }.frame(maxWidth: .infinity, alignment: .leading)
                        HappyHorseSwitch(title: title, isOn: Binding(get: { item.allows(access) }, set: { value in
                            do {
                                switch access {
                                case .files: try manager.setFileAccess(id, value)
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
