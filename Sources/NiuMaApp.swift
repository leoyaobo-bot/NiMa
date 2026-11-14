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
            StatusMenu()
        } label: {
            if let menuIcon {
                Image(nsImage: menuIcon)
                    .renderingMode(.template)
                    .accessibilityLabel(L10n.text("牛马助手"))
            } else {
                Image(systemName: "square.stack.3d.up")
                    .accessibilityLabel(L10n.text("牛马助手"))
            }
        }

        Window(L10n.text("牛马助手"), id: "pdf-conversion") {
            PDFConversionView(model: delegate.pdfTool)
        }
        .windowResizability(.contentMinSize)
        .restorationBehavior(.disabled)

    }
}

private struct StatusMenu: View {
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        Button(L10n.text("PDF 工具")) {
            NSApp.activate()
            openWindow(id: "pdf-conversion")
        }
        Divider()
        Button(L10n.text("退出")) {
            NSApp.terminate(nil)
        }
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    let pdfTool = PDFConversionModel()

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        pdfTool.importing || pdfTool.exporting ? .terminateCancel : .terminateNow
    }

    func applicationWillTerminate(_ notification: Notification) {
        pdfTool.cleanUp()
    }
}
