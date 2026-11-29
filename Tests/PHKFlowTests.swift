import AppKit
import WebKit
import CryptoKit

@main
struct PHKFlowTests {
    @MainActor static func main() async throws {
        _ = NSApplication.shared
        let args = CommandLine.arguments
        let package = try PluginPackage.read(URL(fileURLWithPath: args[1]))
        let root = URL(fileURLWithPath: args[2])
        let catalog = URL(string: args[3])!
        precondition(package.manifest.format == 4 && package.publisher != PluginManager.samplePublisher)
        let local = PluginManager(directory: root.appendingPathComponent("Local"))
        try await local.installFromPanel(package)
        let reloaded = PluginManager(directory: root.appendingPathComponent("Local"))
        try await verifyTool(reloaded, package.id)
        do {
            try await reloaded.installFromPanel(package)
            fatalError("Duplicate build accepted")
        } catch PluginError.version {}
        var newer = package.manifest
        newer.build += 1
        let unrelatedKey = Curve25519.Signing.PrivateKey()
        let unrelatedPackage = try PluginPackage.decode(PluginPackage.sign(newer, with: unrelatedKey))
        do {
            try await reloaded.installFromPanel(unrelatedPackage)
            fatalError("Unrelated author replaced an installed app")
        } catch PluginError.publisher {}
        let market = try await PluginMarket.fetch(directory: catalog, key: PluginManager.samplePublisher)
        let entry = market.entries.first { $0.id == package.id }!
        let user = PluginManager(directory: root.appendingPathComponent("FromMarket"))
        try await user.installFromMarket(entry, directory: catalog, hostBuild: 20)
        try await verifyTool(user, package.id)
        try user.enable(package.id, on: false)
        try user.remove(package.id)
        print("Independent signature, local install, reload, signed catalog install, live tool output, disable and uninstall passed")
    }

    @MainActor static func verifyTool(_ manager: PluginManager, _ id: String) async throws {
        try await manager.openApplication(id)
        guard let window = NSApp.windows.first(where: { $0.identifier?.rawValue == "phk-" + id }),
              let web = window.contentView as? WKWebView else { fatalError("No plugin window") }
        var ready = false
        for _ in 0..<100 {
            if (try? await web.evaluateJavaScript("Boolean(document.querySelector('#clean'))")) as? Bool == true { ready = true; break }
            try await Task.sleep(for: .milliseconds(50))
        }
        precondition(ready)
        let result = try await web.evaluateJavaScript(#"document.querySelector('#items').value=' 牛奶 \n苹果\n牛奶';document.querySelector('#clean').click();document.querySelector('#result').textContent"#)
        precondition(result as? String == "牛奶\n苹果")
        let blocked = try await web.callAsyncJavaScript("""
            const hit = new Promise(resolve => {
                document.addEventListener('securitypolicyviolation', e => resolve(e.effectiveDirective === 'connect-src'), {once:true});
                setTimeout(() => resolve(false), 1500);
            });
            fetch('https://example.invalid/test').catch(() => {});
            return await hit;
            """, arguments: [:], in: nil, contentWorld: .page)
        precondition(blocked as? Bool == true)
        window.close()
    }
}
