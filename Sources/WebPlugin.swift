import AppKit
import WebKit
import zlib

// The PHK v4 profile has one deflated, signed envelope and no extraction paths.
enum PHKArchive {
    static func envelope(_ data: Data) throws -> Data {
        func u16(_ offset: Int) -> Int { Int(data[offset]) | Int(data[offset + 1]) << 8 }
        func u32(_ offset: Int) -> Int { u16(offset) | u16(offset + 2) << 16 }
        let name = Data("plugin.json".utf8)
        let end = data.count - 22
        guard end >= 30 + name.count + 46 + name.count,
              u32(0) == 0x04034b50, u16(6) == 0, u16(8) == 8,
              u16(26) == name.count, u16(28) == 0, data[30..<30+name.count] == name,
              u32(end) == 0x06054b50, u32(end+4) == 0, u16(end+8) == 1,
              u16(end+10) == 1, u16(end+20) == 0 else { throw PluginError.invalid }
        let start = 30 + name.count, compressed = u32(18), size = u32(22)
        let central = start + compressed
        guard size > 0, size <= PluginPackage.sizeLimit, compressed > 0,
              central + 46 + name.count == end, u32(end+16) == central, u32(end+12) == end-central,
              u32(central) == 0x02014b50, u16(central+8) == 0, u16(central+10) == 8,
              u32(central+16) == u32(14), u32(central+20) == compressed, u32(central+24) == size,
              u16(central+28) == name.count, u32(central+30) == 0, u16(central+34) == 0,
              u32(central+42) == 0, data[(central+46)..<end] == name else { throw PluginError.invalid }
        var result = Data(count: size)
        var stream = z_stream()
        guard inflateInit2_(&stream, -MAX_WBITS, ZLIB_VERSION, Int32(MemoryLayout<z_stream>.size)) == Z_OK else { throw PluginError.invalid }
        defer { inflateEnd(&stream) }
        let status = data.withUnsafeBytes { (raw: UnsafeRawBufferPointer) in
            result.withUnsafeMutableBytes { (out: UnsafeMutableRawBufferPointer) in
                stream.next_in = UnsafeMutablePointer(mutating: raw.bindMemory(to: UInt8.self).baseAddress!.advanced(by: start))
                stream.avail_in = UInt32(compressed)
                stream.next_out = out.bindMemory(to: UInt8.self).baseAddress!
                stream.avail_out = UInt32(size)
                return inflate(&stream, Z_FINISH)
            }
        }
        let checksum = result.withUnsafeBytes { crc32(0, $0.bindMemory(to: UInt8.self).baseAddress, UInt32(size)) }
        guard status == Z_STREAM_END, stream.total_in == compressed, stream.total_out == size,
              checksum == u32(14) else { throw PluginError.invalid }
        return result
    }
}

@MainActor
final class WebPluginWindow: NSObject, WKNavigationDelegate, WKUIDelegate, NSWindowDelegate {
    let window: NSWindow
    private let browser: WKWebView
    private var awaitingDocument = true
    private var initialLoad: Result<Void, Error>?

    func waitForContent() async throws {
        let deadline = ContinuousClock.now.advanced(by: .seconds(20))
        while initialLoad == nil {
            guard ContinuousClock.now < deadline else { throw PluginError.launchTimeout }
            try await Task.sleep(for: .milliseconds(80))
        }
        try initialLoad?.get()
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) { initialLoad = .success(()) }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        initialLoad = .failure(error)
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        initialLoad = .failure(error)
    }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) { initialLoad = .failure(PluginError.launchFailed) }


    init(package: PluginPackage, rules: WKContentRuleList) throws {
        guard package.manifest.format == 4, let html = package.manifest.html else { throw PluginError.invalid }
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .nonPersistent()
        config.userContentController.add(rules)
        // WebRTC peer connections can initiate traffic independently of fetch and CSP connect-src.
        let offline = "for (const k of ['RTCPeerConnection','webkitRTCPeerConnection','RTCIceTransport','WebTransport']) Object.defineProperty(globalThis,k,{value:undefined,configurable:false,writable:false});"
        config.userContentController.addUserScript(WKUserScript(source: offline, injectionTime: .atDocumentStart, forMainFrameOnly: false))
        config.allowsAirPlayForMediaPlayback = false
        config.preferences.javaScriptCanOpenWindowsAutomatically = false
        browser = WKWebView(frame: .zero, configuration: config)
        window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 540, height: 410),
                          styleMask: [.titled,.closable,.resizable,.miniaturizable], backing: .buffered, defer: false)
        super.init()
        browser.navigationDelegate = self
        browser.uiDelegate = self
        window.identifier = NSUserInterfaceItemIdentifier("phk-" + package.id)
        window.title = package.manifest.displayName
        window.contentView = browser
        window.delegate = self
        window.isReleasedWhenClosed = false
        window.center()
        let policy = "default-src 'none'; script-src 'unsafe-inline'; style-src 'unsafe-inline'; img-src data:; connect-src 'none'; form-action 'none'; base-uri 'none'; frame-src 'none'; worker-src 'none'; object-src 'none'"
        browser.loadHTMLString("<!doctype html><meta charset=utf-8><meta http-equiv=\"Content-Security-Policy\" content=\""+policy+"\">"+html, baseURL: nil)
    }

    static func rules() async throws -> WKContentRuleList {
        let filters = ["^http:", "^https:", "^ws:", "^wss:", "^ftp:", "^file:"].map {
            ["trigger": ["url-filter": $0], "action": ["type": "block"]]
        }
        let data = try JSONSerialization.data(withJSONObject: filters)
        guard let rules = try await WKContentRuleListStore.default().compileContentRuleList(
            forIdentifier: "phk-offline-v1", encodedContentRuleList: String(decoding: data, as: UTF8.self))
        else { throw PluginError.invalid }
        return rules
    }

    func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction,
                 decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        let initial = awaitingDocument && action.targetFrame?.isMainFrame == true && action.request.url?.absoluteString == "about:blank"
        if initial { awaitingDocument = false }
        decisionHandler(initial ? .allow : .cancel)
    }

    func webView(_ webView: WKWebView, runOpenPanelWith parameters: WKOpenPanelParameters, initiatedByFrame frame: WKFrameInfo,
                 completionHandler: @escaping ([URL]?) -> Void) { completionHandler(nil) }

    func webView(_ webView: WKWebView, requestMediaCapturePermissionFor origin: WKSecurityOrigin, initiatedByFrame frame: WKFrameInfo,
                 type: WKMediaCaptureType, decisionHandler: @escaping (WKPermissionDecision) -> Void) { decisionHandler(.deny) }

    func windowWillClose(_ notification: Notification) {
        browser.stopLoading()
        window.contentView = nil
        didClose?()
    }
    var didClose: (() -> Void)?
}
