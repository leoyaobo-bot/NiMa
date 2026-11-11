import AppKit
import SwiftUI
import FinderSync
import ServiceManagement

@MainActor
final class Client: NSObject, NSApplicationDelegate, ObservableObject {
    @Published var registry = Registry()
    @Published var files: [URL] = []
    @Published var message = ""
    @Published var pending: FinderRequest?
    @Published var tab = 0
    @Published var loginStatus: SMAppService.Status = .notRegistered
    @Published var finderEnabled = false
    private var window: NSWindow?
    private var statusItem: NSStatusItem?
    private let loginService = SMAppService.mainApp
    private let loginConfiguredKey = "loginStartupConfigured"

    func applicationDidFinishLaunching(_ notification: Notification) {
        do { registry = try Registry.read() }
        catch { message = error.localizedDescription }

        let statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        if let iconURL = Bundle.main.url(forResource: "MenuCow", withExtension: "png"),
           let icon = NSImage(contentsOf: iconURL) {
            icon.size = NSSize(width: 18, height: 18)
            icon.isTemplate = true
            statusItem.button?.image = icon
        }
        statusItem.button?.setAccessibilityLabel("牛马助手")
        statusItem.button?.toolTip = "牛马助手"
        let menu = NSMenu()
        let settings = menu.addItem(withTitle: "设置…", action: #selector(openSettings), keyEquivalent: "")
        settings.target = self
        menu.addItem(.separator())
        let quit = menu.addItem(withTitle: "退出", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "")
        quit.target = NSApp
        statusItem.menu = menu
        self.statusItem = statusItem

        refreshSystemStatus()
        if !UserDefaults.standard.bool(forKey: loginConfiguredKey) {
            UserDefaults.standard.set(true, forKey: loginConfiguredKey)
            if loginStatus == .notRegistered { setLoginStartup(true) }
        }
    }

    func applicationDidBecomeActive(_ notification: Notification) {
        refreshSystemStatus()
    }

    @objc private func openSettings() {
        refreshSystemStatus()
        tab = 2
        show()
    }

    func setLoginStartup(_ enabled: Bool) {
        UserDefaults.standard.set(true, forKey: loginConfiguredKey)
        do {
            if enabled {
                if loginService.status == .notRegistered { try loginService.register() }
            } else if loginService.status == .enabled || loginService.status == .requiresApproval {
                try loginService.unregister()
            }
            message = ""
        } catch {
            message = "登录启动设置失败：\(error.localizedDescription)"
        }
        refreshSystemStatus()
    }

    private func refreshSystemStatus() {
        loginStatus = loginService.status
        finderEnabled = FIFinderSyncController.isExtensionEnabled
    }

    private func makeWindow() -> NSWindow {
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 760, height: 540),
                              styleMask: [.titled, .closable, .miniaturizable, .resizable],
                              backing: .buffered, defer: false)
        window.title = "牛马助手"
        window.contentViewController = NSHostingController(rootView: Dashboard(client: self))
        window.isReleasedWhenClosed = false
        window.center()
        return window
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        show()
        return true
    }

    func application(_ application: NSApplication, open urls: [URL]) {
        for url in urls {
            guard url.scheme == "niuma-assistant", url.host == "finder",
                  let encoded = URLComponents(url: url, resolvingAgainstBaseURL: false)?
                    .queryItems?.first(where: { $0.name == "request" })?.value,
                  let data = Data(base64Encoded: encoded),
                  let request = try? JSONDecoder().decode(FinderRequest.self, from: data),
                  !request.files.isEmpty, request.files.allSatisfy(\.isFileURL) else { continue }
            tab = 0
            files = request.files
            pending = request.action == nil ? nil : request
        }
        show()
    }

    private func show() {
        if window == nil { window = makeWindow() }
        window?.makeKeyAndOrderFront(nil)
        NSApp.activate()
    }

    private func change(_ update: (inout Registry) throws -> Void) {
        do {
            var next = try Registry.read()
            try update(&next)
            try next.save()
            registry = next
            message = ""
        } catch { message = error.localizedDescription }
    }

    func chooseFolder() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = true
        if panel.runModal() == .OK {
            change { state in
                for url in panel.urls where !state.folders.contains(url) {
                    state.folders.append(url)
                }
            }
        }
    }

    func removeFolder(_ url: URL) { change { $0.folders.removeAll { $0 == url } } }

    func install() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.json]
        if panel.runModal() == .OK, let url = panel.url {
            change { try $0.install(Data(contentsOf: url)) }
        }
    }

    func toggle(_ plugin: Plugin) {
        change { state in
            if let index = state.plugins.firstIndex(where: { $0.id == plugin.id }) {
                state.plugins[index].enabled = state.plugins[index].enabled == false
            }
        }
    }

    func uninstall(_ plugin: Plugin) {
        let alert = NSAlert()
        alert.messageText = "卸载「\(plugin.name)」？"
        alert.addButton(withTitle: "卸载")
        alert.addButton(withTitle: "取消")
        if alert.runModal() == .alertFirstButtonReturn {
            change { $0.plugins.removeAll { $0.id == plugin.id } }
        }
    }

    func chooseFiles() {
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = true
        if panel.runModal() == .OK { files = panel.urls; pending = nil }
    }

    func open(_ url: URL) {
        if !NSWorkspace.shared.open(url) { message = "无法打开 \(url.absoluteString)" }
    }

    func run(plugin: String, action id: String) {
        pending = nil
        guard let action = registry.actions(for: files).first(where: { $0.plugin.id == plugin && $0.action.id == id })?.action,
              let identifier = action.application,
              let app = NSWorkspace.shared.urlForApplication(withBundleIdentifier: identifier) else {
            message = "操作已停用或所需的本机应用未安装。"
            return
        }
        NSWorkspace.shared.open(files, withApplicationAt: app, configuration: .init()) { [weak self] _, error in
            if let error { Task { @MainActor in self?.message = error.localizedDescription } }
        }
    }
}

struct Dashboard: View {
    @ObservedObject var client: Client

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            TabView(selection: $client.tab) {
                tools.tabItem { Label("工具", systemImage: "square.grid.2x2") }.tag(0)
                plugins.tabItem { Label("插件管理", systemImage: "puzzlepiece.extension") }.tag(1)
                finder.tabItem { Label("Finder", systemImage: "folder") }.tag(2)
            }
            if !client.message.isEmpty {
                Text(client.message).foregroundStyle(.red).textSelection(.enabled)
            }
        }
        .padding(16)
        .frame(minWidth: 600, minHeight: 420)
    }

    private var tools: some View {
        Form {
            Section("文件操作") {
                Button("选择文件…", action: client.chooseFiles)
                ForEach(Array(client.files.enumerated()), id: \.offset) { _, file in
                    Text(file.path).lineLimit(1).help(file.path)
                }
                let matches = client.registry.actions(for: client.files)
                if !client.files.isEmpty && matches.isEmpty {
                    Text("已启用的插件中没有适用于所选文件的操作。").foregroundStyle(.secondary)
                }
                if let pending = client.pending, let plugin = pending.plugin, let id = pending.action,
                   let match = matches.first(where: { $0.plugin.id == plugin && $0.action.id == id }) {
                    HStack {
                        Button("执行「\(match.action.title)」") { client.run(plugin: plugin, action: id) }
                        Button("取消") { client.pending = nil }
                    }
                }
                ForEach(matches, id: \.key) { match in
                    let (plugin, action) = (match.plugin, match.action)
                    Button("\(action.title) · \(plugin.name)") { client.run(plugin: plugin.id, action: action.id) }
                }
            }
            Section("独立工具") {
                ForEach(client.registry.plugins.filter { $0.enabled != false }, id: \.id) { plugin in
                    ForEach(plugin.actions, id: \.id) { action in
                        if let url = action.website {
                            Button("\(action.title) · \(plugin.name)") { client.open(url) }.help(url.absoluteString)
                        }
                    }
                }
                if !client.registry.plugins.contains(where: { $0.enabled != false && $0.actions.contains(where: { $0.website != nil }) }) {
                    Text("尚未安装可独立打开的工具。").foregroundStyle(.secondary)
                }
            }
        }.formStyle(.grouped)
    }

    private var plugins: some View {
        Form {
            Button("安装或更新插件…", action: client.install)
            if client.registry.plugins.isEmpty { Text("尚未安装插件。").foregroundStyle(.secondary) }
            ForEach(client.registry.plugins, id: \.id) { plugin in
                HStack {
                    VStack(alignment: .leading) {
                        Text(plugin.name)
                        Text("\(plugin.id) · 版本 \(plugin.version)").foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button(plugin.enabled == false ? "启用" : "停用") { client.toggle(plugin) }
                    Button("卸载") { client.uninstall(plugin) }
                }
            }
        }.formStyle(.grouped)
    }

    private var finder: some View {
        Form {
            Section("登录启动") {
                Toggle("登录后启动牛马助手", isOn: Binding(
                    get: { client.loginStatus == .enabled || client.loginStatus == .requiresApproval },
                    set: client.setLoginStartup
                ))
                if client.loginStatus == .requiresApproval {
                    Text("请在系统设置中允许牛马助手在登录时打开。")
                    Button("打开登录项设置…") { SMAppService.openSystemSettingsLoginItems() }
                }
            }
            Section("右键入口") {
                Text("启用 Finder 扩展后，右键点击已添加目录内的文件，从「牛马助手」子菜单选择操作。")
                Text(client.finderEnabled ? "Finder 扩展已启用" : "Finder 扩展尚未启用")
                Button("打开 Finder 扩展设置…") { FIFinderSyncController.showExtensionManagementInterface() }
            }
            Section("启用目录") {
                Button("添加目录…", action: client.chooseFolder)
                if client.registry.folders.isEmpty { Text("请添加需要使用右键入口的目录。").foregroundStyle(.secondary) }
                ForEach(client.registry.folders, id: \.self) { url in
                    HStack {
                        Text(url.path)
                        Spacer()
                        Button("移除") { client.removeFolder(url) }
                    }
                }
            }
        }.formStyle(.grouped)
    }
}

@main
struct NiumaAssistant {
    @MainActor static func main() {
        let app = NSApplication.shared
        let client = Client()
        app.setActivationPolicy(.accessory)
        app.delegate = client
        withExtendedLifetime(client) { app.run() }
    }
}
