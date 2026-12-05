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
    @MainActor static func main() throws {
        _ = NSApplication.shared
        URLProtocol.registerClass(SettingsCatalog.self)
        let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let view = HappyHorseSettings(manager: PluginManager(directory: directory), update: ClientUpdater(),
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
