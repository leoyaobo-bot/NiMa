import AppKit
import SwiftUI

@main
struct NiuMaApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    private let menuIcon: NSImage? = {
        guard let url = Bundle.main.url(forResource: "HorseMenu", withExtension: "pdf"),
              let image = NSImage(contentsOf: url) else { return nil }
        image.isTemplate = true
        return image
    }()

    var body: some Scene {
        MenuBarExtra {
            StatusMenu(plugins: delegate.plugins, update: delegate.update, startUpdate: delegate.installUpdate)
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
            HappyHorseSettings(manager: delegate.plugins, update: delegate.update, presentUpdate: delegate.showUpdate)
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
    let plugins: PluginManager
    let update: ClientUpdater
    let startUpdate: () -> Void
    private let menuWidth: CGFloat = 248
    private let panelColor = Color(nsColor: .windowBackgroundColor)
    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            tools
        }
        .padding(8)
        .frame(width: menuWidth)
        .background(panelColor.ignoresSafeArea())
        .background(MenuPanelAnchor(view: panelAnchor).frame(width: 0, height: 0))
    }

    private var tools: some View {
        Group {
            ForEach(plugins.store.items.filter { $0.enabled && $0.package.manifest.opensWindow }) { item in
                Button {
                    panelAnchor.window?.close()
                    Task { @MainActor in
                        do {
                            if item.package.manifest.isWindow && !item.filesAllowed {
                                let native = item.package.manifest.authorWindow
                                guard await PluginPermissionPrompt.request(
                                    title: L10n.text(native ? "允许运行“%@”？" : "允许“%@”处理所选文件？", item.package.manifest.displayName),
                                    detail: L10n.text(native ? "原生应用以当前用户权限运行，可以访问文件和网络。请确认信任此作者。" : "在本机读取所选文件并导出结果。")
                                ), plugins.store.items.contains(where: { $0.enabled && $0.package.bytes == item.package.bytes }) else { return }
                                try plugins.setFileAccess(item.id, true)
                            }
                            try await plugins.openApplication(item.id)
                        } catch { NSAlert(error: error).runModal() }
                    }
                } label: {
                    HStack(spacing: 8) {
                        PluginIcon(package: item.package, size: 16) { menuIcon("doc.text") }
                        Text(verbatim: item.package.manifest.displayName)
                    }.frame(maxWidth: .infinity, alignment: .leading)
                }
                .buttonStyle(MenuRowButtonStyle())
            }
            ForEach(plugins.store.items.filter { $0.enabled && !$0.package.manifest.opensWindow }) { item in
                keepAwakeRow(item)
            }

            if plugins.store.items.contains(where: { $0.enabled }) {
                Divider().padding(.horizontal, 10).padding(.vertical, 2)
            }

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
                Text(item.package.manifest.displayName)
                Circle()
                    .fill(plugins.active(item.id) ? Color(nsColor: .systemGreen) : Color(nsColor: .systemGray))
                    .frame(width: 7, height: 7)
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
                try plugins.toggle(id, on: enabled)
            } catch {
                NSApp.activate()
                NSAlert(error: error).runModal()
            }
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
    private typealias HoverState = SwiftUI.State<Bool>
    @HoverState private var hovered = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .padding(.horizontal, 10)
            .frame(minHeight: 30)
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
