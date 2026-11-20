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
            StatusMenu(keepAwake: delegate.keepAwake, statusBar: delegate.statusBar)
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

        Window(L10n.text("快乐马"), id: "pdf-conversion") {
            PDFConversionView(model: delegate.pdfTool)
        }
        .windowResizability(.contentMinSize)
        .restorationBehavior(.disabled)

    }
}

private struct StatusMenu: View {
    @Environment(\.openWindow) private var openWindow
    let keepAwake: KeepAwake
    let statusBar: StatusBarManager
    private let menuWidth: CGFloat = 248
    private let panelColor = Color(nsColor: .windowBackgroundColor)
    private static let switchScale: CGFloat = {
        let size = NSSwitch().intrinsicContentSize
        return min(1, 36 / size.width, 16 / size.height)
    }()

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            tools
        }
        .padding(8)
        .frame(width: menuWidth)
        .background(panelColor.ignoresSafeArea())
        .task {
            await statusBar.refresh(openSettings: true)
            while !Task.isCancelled {
                do { try await Task.sleep(for: .seconds(2)) } catch { return }
                await statusBar.refreshPresence()
            }
        }
    }

    private var tools: some View {
        Group {
            Button {
                NSApp.activate()
                openWindow(id: "pdf-conversion")
            } label: {
                menuLabel("PDF转换工具", icon: "doc.text")
            }
            .buttonStyle(MenuRowButtonStyle())

            keepAwakeRow

            Divider().padding(.horizontal, 10).padding(.vertical, 2)
            statusBarControls

            Divider().padding(.horizontal, 10).padding(.vertical, 2)
            Button {
                NSApp.terminate(nil)
            } label: {
                menuLabel("退出", icon: "power")
            }
            .buttonStyle(MenuRowButtonStyle())
        }
    }

    private var keepAwakeRow: some View {
        HStack(spacing: 8) {
            HStack(spacing: 8) {
                menuIcon("moon.zzz")
                Text(L10n.text("防止休眠"))
                Circle()
                    .fill(keepAwake.isActive ? Color(nsColor: .systemGreen) : Color(nsColor: .systemGray))
                    .frame(width: 7, height: 7)
                Spacer(minLength: 4)
            }
            .contentShape(Rectangle())
            .onTapGesture { setKeepAwake(!keepAwake.isActive) }
            .accessibilityHidden(true)

            Toggle(L10n.text("防止休眠"), isOn: Binding(
                get: { keepAwake.isActive },
                set: setKeepAwake
            ))
            .labelsHidden()
            .toggleStyle(.switch)
            .controlSize(.small)
            .fixedSize()
            .scaleEffect(Self.switchScale)
            .frame(width: 36, height: 24)
        }
        .padding(.horizontal, 10)
        .frame(minHeight: 30)
    }

    private var statusBarControls: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack {
                menuLabel("状态栏管理", icon: "rectangle.topthird.inset.filled")
                    .accessibilityAddTraits(.isHeader)
                if statusBar.busy && statusBar.items.isEmpty {
                    ProgressView().controlSize(.small)
                }
            }
            if statusBar.trusted {
                if !statusBar.items.isEmpty {
                    HStack(spacing: 6) {
                        Text(L10n.text("点击图标收起或恢复"))
                        Image(systemName: "nosign").foregroundStyle(.red)
                        Text(L10n.text("图标已收起"))
                    }
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .accessibilityHidden(true)
                    statusStrip(online: true)
                    statusStrip(online: false)
                }
            } else {
                Text(L10n.text("请允许快乐马使用辅助功能，以管理菜单栏图标。"))
                    .foregroundStyle(.secondary)
                HStack {
                    Button(L10n.text("启用辅助功能"), action: statusBar.requestPermission)
                    Button(L10n.text("刷新")) {
                        Task { await statusBar.refresh(openSettings: true, recheckPermission: true) }
                    }
                }
                .disabled(statusBar.busy)
            }
            if let message = statusBar.message {
                Text(message).font(.caption).foregroundStyle(.secondary)
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 4)
    }

    private func statusStrip(online: Bool) -> some View {
        let group = statusBar.items.filter { $0.online == online }
        return ScrollView(.horizontal) {
            HStack(spacing: StatusBarTray.gap) {
                ForEach(group) { item in
                    statusButton(item)
                }
            }
            .padding(.vertical, 2)
        }
        .frame(height: StatusBarTray.tile + 7)
        .accessibilityLabel(L10n.text(online ? "在线图标" : "不在线图标"))
    }

    private func statusButton(_ item: StatusBarManager.Item) -> some View {
        let collected = statusBar.collected.contains(item.id)
        let feedback = statusBar.toggleFeedback(for: item.id)
        let accessibilityValue: String
        switch feedback {
        case .visible: accessibilityValue = "未收起"
        case .hiding: accessibilityValue = "正在收起"
        case .hidden: accessibilityValue = "图标已收起"
        case .restoring: accessibilityValue = "正在恢复"
        }
        let action = L10n.text(collected ? "恢复或取消预设收起" : "收起或预设收起")
        return Button {
            Task { await statusBar.toggleCollected(for: item) }
        } label: {
            statusIcon(item)
                .frame(width: StatusBarTray.tile, height: StatusBarTray.tile)
                .foregroundStyle(item.online ? Color.accentColor : Color.secondary)
                .opacity(item.online ? 1 : 0.65)
                .background(item.online && !item.isThirdParty ? Color.accentColor.opacity(0.13) : Color.clear,
                            in: RoundedRectangle(cornerRadius: 6))
                .overlay(alignment: .topTrailing) {
                    if feedback == .hidden {
                        Image(systemName: "nosign")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(.red)
                            .padding(2)
                            .background(panelColor, in: Circle())
                            .accessibilityHidden(true)
                    } else if feedback == .hiding || feedback == .restoring {
                        ProgressView()
                            .controlSize(.mini)
                            .scaleEffect(0.7)
                            .frame(width: 14, height: 14)
                            .background(panelColor, in: Circle())
                            .accessibilityHidden(true)
                    }
                }
                .contentShape(Rectangle())
        }
        .buttonStyle(.borderless)
        .help(L10n.text("%@ · %@", item.displayTitle, action))
        .accessibilityLabel(item.displayTitle)
        .accessibilityValue(L10n.text(accessibilityValue))
        .accessibilityHint(action)
        .disabled(statusBar.busy)
    }

    @ViewBuilder
    private func statusIcon(_ item: StatusBarManager.Item) -> some View {
        let appIconSize: CGFloat = 22
        let appIcon = item.isThirdParty ? item.fallbackIcon : nil
        if let icon = appIcon ?? item.glyph.flatMap(NSImage.init(data:)) {
            StatusBarRasterIcon(image: icon, width: item.isThirdParty ? appIconSize : 18,
                                height: item.isThirdParty ? appIconSize : 17, online: item.online,
                                isAppIcon: item.isThirdParty)
        } else if item.isComputerUseHelper {
            Image(systemName: "cursorarrow.click")
                .font(.system(size: 19))
                .accessibilityHidden(true)
        } else {
            Image(systemName: item.symbol)
                .font(.system(size: item.isThirdParty ? 20 : 15))
                .accessibilityHidden(true)
        }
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

    private func setKeepAwake(_ enabled: Bool) {
        do {
            try keepAwake.setEnabled(enabled)
        } catch {
            NSApp.activate()
            NSAlert(error: error).runModal()
        }
    }
}

struct StatusBarRasterIcon: View {
    let image: NSImage
    let width: CGFloat
    let height: CGFloat
    let online: Bool
    let isAppIcon: Bool

    var displayImage: NSImage {
        if online && isAppIcon { return image }
        let size = NSSize(width: width, height: height)
        let accent = online ? NSColor.controlAccentColor : nil
        return Self.rasterize(image, at: size, accent: accent)
    }

    var body: some View {
        Image(nsImage: displayImage)
            .renderingMode(.original)
            .resizable()
            .scaledToFit()
            .frame(width: width, height: height)
            .accessibilityHidden(true)
    }

    static func rasterize(_ image: NSImage, at size: NSSize, accent: NSColor?) -> NSImage {
        // Bake the color into the bitmap before handing it to the menu bar view.
        var rect = CGRect(x: 0, y: 0, width: size.width * 2, height: size.height * 2)
        guard let source = image.cgImage(forProposedRect: &rect, context: nil, hints: nil) else { return image }
        let scale = min(1, size.width * 2 / CGFloat(source.width), size.height * 2 / CGFloat(source.height))
        let width = max(1, Int((CGFloat(source.width) * scale).rounded()))
        let height = max(1, Int((CGFloat(source.height) * scale).rounded()))
        let colorSpace = NSColorSpace.sRGB.cgColorSpace
        let format = CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue
        guard let colorSpace, let bitmap = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8,
                                                    bytesPerRow: width * 4, space: colorSpace, bitmapInfo: format),
              let bytes = bitmap.data?.assumingMemoryBound(to: UInt8.self) else { return image }
        bitmap.draw(source, in: CGRect(x: 0, y: 0, width: width, height: height))

        let color = accent?.usingColorSpace(.sRGB)
        let strength = color == nil ? 0.0 : 0.7
        let tint = [color?.redComponent ?? 0, color?.greenComponent ?? 0, color?.blueComponent ?? 0]
        for pixel in stride(from: 0, to: height * bitmap.bytesPerRow, by: 4) {
            let luminance = 0.2126 * CGFloat(bytes[pixel])
                + 0.7152 * CGFloat(bytes[pixel + 1])
                + 0.0722 * CGFloat(bytes[pixel + 2])
            let alpha = CGFloat(bytes[pixel + 3])
            let shade = luminance * (1 - strength)
            for channel in tint.indices {
                bytes[pixel + channel] = UInt8((shade + alpha * strength * tint[channel]).rounded())
            }
        }
        guard let result = bitmap.makeImage() else { return image }
        return NSImage(cgImage: result, size: image.size)
    }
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
    let pdfTool = PDFConversionModel()
    let keepAwake = KeepAwake()
    let statusBar = StatusBarManager()
    private var checkingTermination = false

    func applicationDidFinishLaunching(_ notification: Notification) {
        Task { await statusBar.startSession() }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard !pdfTool.importing, !pdfTool.exporting else { return .terminateCancel }
        guard !checkingTermination else { return .terminateLater }
        checkingTermination = true
        Task {
            let remaining = await statusBar.restoreForQuit()
            if remaining > 0 {
                let alert = NSAlert()
                alert.messageText = L10n.text("部分菜单栏图标未能恢复")
                alert.informativeText = L10n.text("还有 %lld 个图标未恢复。可以取消退出，检查辅助功能权限后重试。", remaining)
                alert.addButton(withTitle: L10n.text("取消"))
                alert.addButton(withTitle: L10n.text("仍然退出"))
                sender.activate()
                if alert.runModal() == .alertFirstButtonReturn {
                    checkingTermination = false
                    sender.reply(toApplicationShouldTerminate: false)
                    await statusBar.resumeAfterCancelledQuit()
                    return
                }
            }
            sender.reply(toApplicationShouldTerminate: true)
        }
        return .terminateLater
    }

    func applicationWillTerminate(_ notification: Notification) {
        try? keepAwake.setEnabled(false)
        pdfTool.cleanUp()
    }
}
