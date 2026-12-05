import AppKit
import SwiftUI

@main
struct NiuMaApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    private typealias LocalState = SwiftUI.State
    @LocalState private var quickStart = false
    @LocalState private var marketTab = 0
    private let menuIcon: NSImage? = {
        guard let url = Bundle.main.url(forResource: "HorseMenu", withExtension: "pdf"),
              let image = NSImage(contentsOf: url) else { return nil }
        image.isTemplate = true
        return image
    }()

    var body: some Scene {
        MenuBarExtra {
            StatusMenu(plugins: delegate.plugins, update: delegate.update, startUpdate: delegate.installUpdate) {
                quickStart = false
                marketTab = 0
            }
            .disabled(delegate.update.busy)
            .onAppear { delegate.refreshUpdateIfNeeded() }
        } label: {
            if let menuIcon {
                Image(nsImage: menuIcon)
                    .renderingMode(.template)
                    .accessibilityLabel(L10n.text("快乐马"))
            } else {
                Image(systemName: "square.stack.3d.up")
                    .accessibilityLabel(L10n.text("快乐马"))
            }
        }
        .menuBarExtraStyle(.window)

        Window(L10n.text("制作防止休眠插件"), id: "plugin-author") {
            PluginAuthorView(sample: delegate.plugins.sample)
        }
        .defaultSize(width: 580, height: 430)
        .defaultLaunchBehavior(.suppressed)
        .restorationBehavior(.disabled)

        Window(L10n.text("设置"), id: "settings") {
            HappyHorseSettings(manager: delegate.plugins, update: delegate.update, quickStart: $quickStart,
                              marketTab: $marketTab, presentUpdate: delegate.showUpdate)
        }
        .defaultSize(width: 820, height: 460)
        .defaultLaunchBehavior(.suppressed)
        .restorationBehavior(.disabled)


    }
}

private struct StatusMenu: View {
    @Environment(\.openWindow) private var openWindow
    private typealias LocalState = SwiftUI.State
    @LocalState private var panelAnchor = NSView()
    @LocalState private var openingID: String?
    @LocalState private var launchFailure: (id: String, message: String)?
    @LocalState private var menuVisit = UUID()
    @LocalState private var query = ""
    @LocalState private var ranking: [String: Int] = [:]
    let plugins: PluginManager
    let update: ClientUpdater
    let startUpdate: () -> Void
    let selectMarketplace: () -> Void
    private let menuWidth: CGFloat = 248
    private let visibleToolRows = 8
    private let rowHeight: CGFloat = 30
    private let rowSpacing: CGFloat = 4
    private let panelColor = Color(nsColor: .windowBackgroundColor)
    var body: some View {
        let enabled = plugins.store.items.filter(\.enabled)
        let searchable = enabled.count > visibleToolRows
        let results = PluginManager.menuResults(enabled, query: searchable ? query : "", counts: ranking)
        return VStack(alignment: .leading, spacing: rowSpacing) {
            if enabled.isEmpty {
                Button {
                    selectMarketplace()
                    openTool("settings")
                } label: {
                    VStack(spacing: 7) {
                        openBoxIcon
                        HStack(spacing: 2) {
                            Text(L10n.text("前往应用市场"))
                            Image(systemName: "chevron.right")
                                .font(.system(size: 10, weight: .medium))
                                .accessibilityHidden(true)
                        }
                        .font(.system(size: 13))
                        .foregroundStyle(Color.accentColor)
                    }
                    .padding(.top, 16)
                    .padding(.bottom, 12)
                    .frame(maxWidth: .infinity)
                    .contentShape(Rectangle())
                }
                .buttonStyle(MenuRowButtonStyle(minimumHeight: 108))
            } else {
                if searchable {
                    MenuSearchField(query: $query)
                        .frame(height: 24).padding(.horizontal, 4)
                    ScrollView(.vertical) {
                        LazyVStack(alignment: .leading, spacing: rowSpacing) {
                            if results.isEmpty {
                                Text(L10n.text("没有找到匹配的应用")).font(.callout).foregroundStyle(.secondary)
                                    .padding(.horizontal, 10).padding(.vertical, 8)
                            } else {
                                toolRows(results)
                            }
                        }
                    }
                    .id(query)
                    .frame(height: CGFloat(visibleToolRows) * (rowHeight + rowSpacing) - rowSpacing)
                } else {
                    toolRows(results)
                }
            }
            Divider().padding(.horizontal, 10).padding(.vertical, 2)
            footer
        }
        .padding(8)
        .frame(width: menuWidth)
        .onAppear { ranking = plugins.menuUseCounts; menuVisit = UUID() }
        .onDisappear { query = "" }
        .onChange(of: searchable) { if !searchable { query = "" } }
        .background(panelColor.ignoresSafeArea())
        .background(MenuPanelAnchor(view: panelAnchor).frame(width: 0, height: 0))
    }

    private var openBoxIcon: some View {
        Path { box in
            // The two unfolded flaps share the upper rim of the box.
            box.addLines([CGPoint(x: 5, y: 13), CGPoint(x: 22, y: 5),
                          CGPoint(x: 28, y: 12), CGPoint(x: 11, y: 20)])
            box.closeSubpath()
            box.move(to: CGPoint(x: 28, y: 12))
            box.addLine(to: CGPoint(x: 34, y: 5))
            box.addLine(to: CGPoint(x: 51, y: 13))
            box.addLine(to: CGPoint(x: 45, y: 20))
            box.closeSubpath()

            box.move(to: CGPoint(x: 11, y: 20))
            box.addLine(to: CGPoint(x: 5, y: 27))
            box.addLine(to: CGPoint(x: 22, y: 35))
            box.addLine(to: CGPoint(x: 28, y: 28))
            box.closeSubpath()
            box.move(to: CGPoint(x: 28, y: 28))
            box.addLine(to: CGPoint(x: 34, y: 35))
            box.addLine(to: CGPoint(x: 51, y: 27))
            box.addLine(to: CGPoint(x: 45, y: 20))
            box.closeSubpath()

            box.move(to: CGPoint(x: 11, y: 30))
            box.addLine(to: CGPoint(x: 11, y: 42))
            box.addLine(to: CGPoint(x: 28, y: 50))
            box.addLine(to: CGPoint(x: 45, y: 42))
            box.addLine(to: CGPoint(x: 45, y: 30))
            box.move(to: CGPoint(x: 28, y: 28))
            box.addLine(to: CGPoint(x: 28, y: 50))
        }
        .stroke(style: StrokeStyle(lineWidth: 1.8, lineCap: .round, lineJoin: .round))
        .frame(width: 56, height: 56)
        .foregroundStyle(.secondary)
        .accessibilityHidden(true)
    }

    private func toolRows(_ enabled: [InstalledPlugin]) -> some View {
        ForEach(enabled) { item in
            if item.package.manifest.opensWindow {
                Button { openPlugin(item) } label: {
                    HStack(spacing: 8) {
                        PluginIcon(package: item.package, size: 16) { menuIcon("doc.text") }
                        Text(verbatim: item.package.manifest.displayName).lineLimit(1)
                        Spacer(minLength: 0)
                        if openingID == item.id {
                            ProgressView().controlSize(.mini)
                                .accessibilityLabel(L10n.text("正在打开应用…"))
                        }
                    }.frame(maxWidth: .infinity, alignment: .leading)
                }
                .buttonStyle(MenuRowButtonStyle())
                .disabled(openingID != nil)
                if let failure = launchFailure, failure.id == item.id {
                    Text(verbatim: failure.message).font(.caption).foregroundStyle(.secondary)
                        .padding(.horizontal, 10).fixedSize(horizontal: false, vertical: true)
                }
            } else {
                keepAwakeRow(item)
            }
        }
    }

    private func openPlugin(_ item: InstalledPlugin) {
        guard openingID == nil else { return }
        openingID = item.id
        launchFailure = nil
        let visit = menuVisit
        let panel = panelAnchor.window
        Task { @MainActor in
            defer { openingID = nil }
            do {
                if item.package.manifest.isWindow && !item.filesAllowed {
                    let native = item.package.manifest.authorWindow
                    guard await PluginPermissionPrompt.request(
                        title: L10n.text(native ? "允许运行“%@”？" : "允许“%@”处理所选文件？", item.package.manifest.displayName),
                        detail: L10n.text(native ? "原生应用以当前用户权限运行，可以访问文件和网络。请确认信任此作者。" : "在本机读取所选文件并导出结果。"),
                        parent: panel
                    ), plugins.store.items.contains(where: { $0.enabled && $0.package.bytes == item.package.bytes }) else { return }
                    try plugins.setFileAccess(item.id, true)
                }
                try await plugins.openApplication(item.id)
                plugins.recordMenuUse(item.id)
                if menuVisit == visit { panel?.close() }
            } catch {
                launchFailure = (item.id, error.localizedDescription)
            }
        }
    }

    private var footer: some View {
        Group {
            HStack(spacing: 2) {
                Button { openTool("settings") } label: {
                    menuLabel("设置", icon: "gearshape")
                }
                .buttonStyle(MenuRowButtonStyle())

                if update.status != .current {
                    Button {
                        panelAnchor.window?.close()
                        startUpdate()
                    } label: {
                        Image(systemName: "arrow.up.circle.fill")
                            .font(.system(size: 17, weight: .medium))
                            .foregroundStyle(Color.accentColor)
                            .frame(width: 30, height: 30)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .disabled(update.phase == .checking)
                    .help(L10n.text("更新快乐马"))
                    .accessibilityLabel(L10n.text("更新快乐马"))
                }
            }

            Button {
                NSApp.terminate(nil)
            } label: {
                menuLabel("退出", icon: "power")
            }
            .buttonStyle(MenuRowButtonStyle())
        }
    }

    private func openTool(_ id: String) {
        panelAnchor.window?.close()
        NSApp.activate()
        openWindow(id: id)
    }

    private func keepAwakeRow(_ item: InstalledPlugin) -> some View {
        HStack(spacing: 8) {
            HStack(spacing: 8) {
                PluginIcon(package: item.package, size: 16) {
                    menuIcon(item.requestedAccess.contains(.power) ? "moon.zzz" : "switch.2")
                }
                Text(item.package.manifest.displayName).lineLimit(1)
                if plugins.starting(item.id) {
                    ProgressView().controlSize(.mini).accessibilityLabel(L10n.text("正在打开应用…"))
                } else {
                    Circle()
                        .fill(plugins.active(item.id) ? Color(nsColor: .systemGreen) : Color(nsColor: .systemGray))
                        .frame(width: 7, height: 7)
                }
                Spacer(minLength: 4)
            }
            .contentShape(Rectangle())
            .onTapGesture { setKeepAwake(item.id, !plugins.active(item.id)) }
            .accessibilityHidden(true)

            HappyHorseSwitch(title: item.package.manifest.displayName, isOn: Binding(
                get: { plugins.active(item.id) },
                set: { setKeepAwake(item.id, $0) }
            ))
        }
        .padding(.horizontal, 10)
        .frame(minHeight: 30)
        .disabled(plugins.starting(item.id))
    }

    private func menuLabel(_ key: String, icon: String) -> some View {
        HStack(spacing: 8) {
            menuIcon(icon)
            Text(L10n.text(key))
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func menuIcon(_ name: String) -> some View {
        Image(systemName: name)
            .font(.system(size: 13))
            .foregroundStyle(.secondary)
            .frame(width: 16)
            .accessibilityHidden(true)
    }

    private func setKeepAwake(_ id: String, _ enabled: Bool) {
        let item = plugins.store.items.first { $0.id == id }
        let needsPermission = enabled && item?.requestedAccess.contains(.power) == true && item?.powerAllowed == false
        if needsPermission { panelAnchor.window?.close() }
        Task { @MainActor in
            do {
                if needsPermission, let item {
                    guard await PluginPermissionPrompt.request(
                        title: L10n.text("允许“%@”控制空闲休眠？", item.package.manifest.displayName),
                        detail: L10n.text("开启菜单开关时，防止 Mac 因空闲而休眠或熄屏。")
                    ), plugins.store.items.contains(where: { $0.enabled && $0.package.bytes == item.package.bytes }) else { return }
                    try plugins.setPowerAllowed(id, true)
                }
                try await plugins.toggle(id, on: enabled)
                plugins.recordMenuUse(id)
            } catch is CancellationError {
                return
            } catch {
                NSApp.activate()
                NSAlert(error: error).runModal()
            }
        }
    }
}

private struct MenuSearchField: NSViewRepresentable {
    @Binding var query: String

    func makeCoordinator() -> Coordinator { Coordinator(query: $query) }

    func makeNSView(context: Context) -> NSSearchField {
        let field = NSSearchField()
        let label = L10n.text("搜索应用")
        field.placeholderString = label
        field.setAccessibilityLabel(label)
        field.delegate = context.coordinator
        field.target = context.coordinator
        field.action = #selector(Coordinator.searchChanged(_:))
        field.sendsSearchStringImmediately = true
        return field
    }

    func updateNSView(_ field: NSSearchField, context: Context) {
        if field.stringValue != query { field.stringValue = query }
    }

    final class Coordinator: NSObject, NSSearchFieldDelegate {
        let query: Binding<String>
        init(query: Binding<String>) { self.query = query }

        @objc func searchChanged(_ field: NSSearchField) { query.wrappedValue = field.stringValue }

        func controlTextDidChange(_ notification: Notification) {
            if let field = notification.object as? NSSearchField { searchChanged(field) }
        }

        func control(_ control: NSControl, textView: NSTextView, doCommandBy selector: Selector) -> Bool {
            guard selector == #selector(NSResponder.cancelOperation(_:)), !textView.hasMarkedText(),
                  !control.stringValue.isEmpty else { return false }
            textView.string = ""
            control.stringValue = ""
            query.wrappedValue = ""
            return true
        }
    }
}

// The source window stays identifiable even when the tool already has a key window.
private struct MenuPanelAnchor: NSViewRepresentable {
    let view: NSView

    func makeNSView(context: Context) -> NSView { view }
    func updateNSView(_ nsView: NSView, context: Context) {}
}

private struct MenuRowButtonStyle: ButtonStyle {
    var minimumHeight: CGFloat = 30
    private typealias HoverState = SwiftUI.State<Bool>
    @HoverState private var hovered = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .padding(.horizontal, 10)
            .frame(minHeight: minimumHeight)
            .background {
                RoundedRectangle(cornerRadius: 6)
                    .fill(.primary.opacity(configuration.isPressed ? 0.13 : hovered ? 0.08 : 0))
            }
            .contentShape(Rectangle())
            .onHover { hovered = $0 }
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    let plugins = PluginManager()
    let update = ClientUpdater()
    private var updateWindow: NSWindow?
    private var lastCheck: Date?
    private var promptedBuild: Int?

    func applicationDidFinishLaunching(_ notification: Notification) {
        refreshUpdateIfNeeded()
    }

    func refreshUpdateIfNeeded() {
        let interval: TimeInterval = update.phase == .unavailable ? 30 : 300
        if let lastCheck, Date().timeIntervalSince(lastCheck) < interval { return }
        guard !update.busy, update.phase != .needsRestart else { return }
        lastCheck = Date()
        Task {
            await update.check()
            if update.blocksInstallation, let build = update.release?.build, promptedBuild != build {
                showUpdate()
            }
        }
    }

    func showUpdate() {
        if update.blocksInstallation { promptedBuild = update.release?.build }
        if updateWindow == nil {
            let view = ClientUpdateSheet(update: update, canRestart: { self.plugins.readyForHostUpdate },
                beforeQuit: plugins.stopAll, close: { [weak self] in self?.updateWindow?.orderOut(nil) })
            let window = NSWindow(contentViewController: NSHostingController(rootView: view))
            window.styleMask = [.titled]
            window.title = L10n.text("快乐马")
            window.isReleasedWhenClosed = false
            window.center()
            updateWindow = window
        }
        NSApp.activate()
        updateWindow?.makeKeyAndOrderFront(nil)
    }

    func installUpdate() {
        showUpdate()
        Task { await update.install(canRestart: { self.plugins.readyForHostUpdate }, beforeQuit: plugins.stopAll) }
    }


    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }

    func applicationWillTerminate(_ notification: Notification) {
        plugins.stopAll()
    }
}
