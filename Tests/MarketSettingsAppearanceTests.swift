import AppKit
import SwiftUI

// Run this executable once per catalog state and appearance, with no external requests.
private final class SettingsCatalog: URLProtocol {
    override class func canInit(with request: URLRequest) -> Bool {
        RepositorySource.allCases.contains { request.url == $0.store.appending(path: "browse.json") }
    }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
        if CommandLine.arguments.contains("loading") { return }
        if CommandLine.arguments.contains("offline") {
            client?.urlProtocol(self, didFailWithError: URLError(.notConnectedToInternet))
            return
        }
        let data = try! Data(contentsOf: URL(fileURLWithPath: "Tests/Fixtures/NiuMaStore-empty.json"))
        let response = HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: data)
        client?.urlProtocolDidFinishLoading(self)
    }
    override func stopLoading() {}
}

@main
struct MarketSettingsAppearanceTests {
    static func checkDownloadAmounts() {
        let cases: [(Int64, Int64, String)] = [
            (0, 999, "0 / 999 B"),
            (500, 1_000, "0.5 / 1 KB"),
            (500_000, 1_000_000, "0.5 / 1 MB"),
            (57_714_359, 92_895_559, "57.7 / 92.9 MB"),
            (1_200_000_000, 1_200_000_000, "1.2 / 1.2 GB")
        ]
        for locale in ["en_US", "zh_CN"] {
            for (received, total, expected) in cases {
                let actual = MarketDownloadStyle.amount(received: received, total: total, locale: Locale(identifier: locale))
                precondition(actual == expected, "Expected \(expected), got \(actual)")
            }
        }
        print("PASS adaptive byte units for market downloads")
    }
    @MainActor static func checkKeyboardSelection(_ manager: PluginManager) throws {
        let package = try PluginPackage.read(URL(fileURLWithPath: "Tests/Fixtures/KeepAwake-v3.hhplugin"))
        try manager.install(package)
        let view = PluginManagementView(manager: manager, tab: .constant(1), allowInstallation: { true })
        let window = NSWindow(contentViewController: NSHostingController(rootView: view))
        defer { window.orderOut(nil) }
        window.orderBack(nil)
        func settle() { RunLoop.main.run(until: Date().addingTimeInterval(0.12)) }
        func field(in view: NSView) -> NSSearchField? {
            if let search = view as? NSSearchField { return search }
            return view.subviews.lazy.compactMap { field(in: $0) }.first
        }
        settle()
        let search = field(in: window.contentView!)!
        window.makeFirstResponder(search)
        let editor = window.fieldEditor(false, for: search) as! NSTextView
        let prefix = String(package.manifest.displayName.prefix(1))
        editor.insertText(prefix, replacementRange: NSRange(location: 0, length: 0))
        settle()
        editor.doCommand(by: #selector(NSResponder.cancelOperation(_:)))
        settle()
        precondition(search.stringValue == prefix, "Escape should dismiss suggestions before clearing the query")
        editor.doCommand(by: #selector(NSResponder.moveDown(_:)))
        settle()
        editor.doCommand(by: #selector(NSResponder.insertNewline(_:)))
        settle()
        precondition(search.stringValue == package.manifest.displayName, "Return should select the highlighted app")
        editor.doCommand(by: #selector(NSResponder.cancelOperation(_:)))
        settle()
        precondition(search.stringValue.isEmpty, "Escape should clear a submitted search")
        print("PASS installed search, keyboard selection and Escape")
    }

    @MainActor static func main() throws {
        checkDownloadAmounts()
        _ = NSApplication.shared
        URLProtocol.registerClass(SettingsCatalog.self)
        let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let manager = PluginManager(directory: directory)
        if CommandLine.arguments.contains("keyboard") {
            try checkKeyboardSelection(manager)
            return
        }
        let view = HappyHorseSettings(manager: manager, update: ClientUpdater(),
                                     quickStart: .constant(false), marketTab: .constant(0), presentUpdate: {})
        let dark = CommandLine.arguments.contains("dark")
        // Render the prototype's sRGB swatch in the same bitmap to account for the display profile.
        let rgb8 = dark ? [49, 51, 54] : [241, 242, 244]
        let reference = NSColor(srgbRed: CGFloat(rgb8[0]) / 255, green: CGFloat(rgb8[1]) / 255,
                                blue: CGFloat(rgb8[2]) / 255, alpha: 1)
        let contentWithReference = view.overlay(alignment: .trailing) {
            Color(nsColor: reference).frame(width: 12, height: 12)
        }
        let window = NSWindow(contentViewController: NSHostingController(rootView: contentWithReference))
        window.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
        window.setContentSize(NSSize(width: 820, height: 460))
        window.orderBack(nil)
        RunLoop.main.run(until: Date().addingTimeInterval(0.65))
        let content = window.contentView!
        func hasSearch(_ view: NSView) -> Bool {
            if let field = view as? NSTextField, field.isEditable,
               field.placeholderString == L10n.text("搜索应用"), !field.isHiddenOrHasHiddenAncestor { return true }
            return view.subviews.contains(where: hasSearch)
        }
        let bitmap = content.bitmapImageRepForCachingDisplay(in: content.bounds)!
        content.cacheDisplay(in: content.bounds, to: bitmap)
        func sample(x: Int) -> [Int] {
            let pixel = bitmap.colorAt(x: x, y: bitmap.pixelsHigh / 2)!.usingColorSpace(.sRGB)!
            return [pixel.redComponent, pixel.greenComponent, pixel.blueComponent].map { Int(($0 * 255).rounded()) }
        }
        let rgb = sample(x: bitmap.pixelsWide / 10)
        let expected = sample(x: bitmap.pixelsWide - 6)
        let search = hasSearch(content)
        print("Search visible: \(search), sidebar RGB: \(rgb), expected: \(expected)")
        if !search || !zip(rgb, expected).allSatisfy({ abs($0 - $1) <= 2 }) { exit(1) }
    }
}
