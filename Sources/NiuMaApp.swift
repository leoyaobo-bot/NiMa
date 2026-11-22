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
            StatusMenu(plugins: delegate.plugins)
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

        Window(L10n.text("插件管理"), id: "plugin-manager") {
            PluginManagementView(manager: delegate.plugins)
        }
        .defaultSize(width: 560, height: 350)
        .defaultLaunchBehavior(.suppressed)
        .restorationBehavior(.disabled)


    }
}

private struct StatusMenu: View {
    @Environment(\.openWindow) private var openWindow
    private typealias LocalState = SwiftUI.State
    @LocalState private var panelAnchor = NSView()
    let plugins: PluginManager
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
            ForEach(plugins.store.items.filter { $0.enabled && $0.package.manifest.isWindow }) { item in
                Button {
                    panelAnchor.window?.close()
                    Task { @MainActor in
                        do {
                            if !item.filesAllowed {
                                let alert = NSAlert()
                                alert.messageText = L10n.text("允许“%@”处理所选文件？", item.package.manifest.displayName)
                                alert.informativeText = L10n.text("在本机读取所选文件并导出结果。")
                                alert.addButton(withTitle: L10n.text("允许"))
                                alert.addButton(withTitle: L10n.text("取消"))
                                NSApp.activate()
                                guard alert.runModal() == .alertFirstButtonReturn else { return }
                                try plugins.setFileAccess(item.id, true)
                            }
                            try await plugins.openApplication(item.id)
                        } catch { NSAlert(error: error).runModal() }
                    }
                } label: {
                    menuLabel(item.package.manifest.displayName, icon: "doc.text")
                }
                .buttonStyle(MenuRowButtonStyle())
            }
            ForEach(plugins.store.items.filter { $0.enabled && !$0.package.manifest.isWindow }) { item in
                keepAwakeRow(item)
            }

            Divider().padding(.horizontal, 10).padding(.vertical, 2)

            Button {
                openTool("plugin-manager")
            } label: {
                menuLabel("插件管理", icon: "puzzlepiece.extension")
            }
            .buttonStyle(MenuRowButtonStyle())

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
                menuIcon("moon.zzz")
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
        do {
            if enabled, let item = plugins.store.items.first(where: { $0.id == id }), !item.powerAllowed {
                let alert = NSAlert()
                alert.messageText = L10n.text("允许“%@”控制空闲休眠？", item.package.manifest.displayName)
                alert.informativeText = L10n.text("开启菜单开关时，防止 Mac 因空闲而休眠或熄屏。")
                alert.addButton(withTitle: L10n.text("允许"))
                alert.addButton(withTitle: L10n.text("取消"))
                NSApp.activate()
                guard alert.runModal() == .alertFirstButtonReturn else { return }
                try plugins.setPowerAllowed(id, true)
            }
            try plugins.toggle(id, on: enabled)
        } catch {
            NSApp.activate()
            NSAlert(error: error).runModal()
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

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }

    func applicationWillTerminate(_ notification: Notification) {
        plugins.stopAll()
    }
}
