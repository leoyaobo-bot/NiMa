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
            StatusMenu(keepAwake: delegate.keepAwake)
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

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Button {
                NSApp.activate()
                openWindow(id: "pdf-conversion")
            } label: {
                menuLabel("PDF转换工具", icon: "doc.text")
            }
            .buttonStyle(MenuRowButtonStyle())

            Toggle(isOn: Binding(
                get: { keepAwake.isActive },
                set: setKeepAwake
            )) {
                HStack(spacing: 8) {
                    menuIcon("moon.zzz")
                    Text(L10n.text("防止休眠"))
                    Circle()
                        .fill(keepAwake.isActive ? Color(nsColor: .systemGreen) : Color(nsColor: .systemGray))
                        .frame(width: 7, height: 7)
                        .accessibilityHidden(true)
                    Spacer(minLength: 12)
                }
            }
            .toggleStyle(.switch)
            .controlSize(.small)
            .padding(.horizontal, 10)
            .frame(minHeight: 30)

            Divider()
                .padding(.horizontal, 10)
                .padding(.vertical, 2)
            Button {
                NSApp.terminate(nil)
            } label: {
                menuLabel("退出", icon: "power")
            }
            .buttonStyle(MenuRowButtonStyle())
        }
        .padding(8)
        .frame(width: 220)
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

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        pdfTool.importing || pdfTool.exporting ? .terminateCancel : .terminateNow
    }

    func applicationWillTerminate(_ notification: Notification) {
        try? keepAwake.setEnabled(false)
        pdfTool.cleanUp()
    }
}
