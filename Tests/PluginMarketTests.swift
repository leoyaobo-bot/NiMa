import Foundation
import CryptoKit

// Exercise the HTTPS client without publishing fixtures or using a public server.
private final class MarketFixtureProtocol: URLProtocol {
    static var directory: URL!
    override class func canInit(with request: URLRequest) -> Bool { request.url?.host == "market.example" }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
        guard let url = request.url else { return }
        let filename = url.lastPathComponent
        do {
            let bytes = try Data(contentsOf: Self.directory.appendingPathComponent(filename), options: .mappedIfSafe)
            let response = HTTPURLResponse(url: url, statusCode: 200, httpVersion: "HTTP/1.1",
                                           headerFields: ["Content-Length": String(bytes.count)])!
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: bytes)
            client?.urlProtocolDidFinishLoading(self)
        } catch { client?.urlProtocol(self, didFailWithError: error) }
    }
    override func stopLoading() {}
}

@main
struct PluginMarketTests {
    @MainActor static func main() async throws {
        let source = URL(fileURLWithPath: CommandLine.arguments[1])
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let manager = PluginManager(directory: root)
        if let flag = CommandLine.arguments.firstIndex(of: "--native-catalog") {
            let key = try Data(contentsOf: URL(fileURLWithPath: CommandLine.arguments[flag + 1]))
            MarketFixtureProtocol.directory = source
            let config = URLSessionConfiguration.ephemeral
            config.protocolClasses = [MarketFixtureProtocol.self]
            let session = URLSession(configuration: config)
            defer { session.invalidateAndCancel() }
            let remote = URL(string: "https://market.example/apps/")!
            let catalog = try await PluginMarket.fetch(directory: remote, key: key, session: session)
            precondition(Set(catalog.entries.compactMap(\.action)) == ["native.window", "native.toggle"])
            for entry in catalog.entries {
                precondition(entry.state(installed: nil, host: 23) == .incompatible)
                var mismatched = entry
                mismatched.action = nil
                precondition((try? mismatched.package(in: source, publisher: key)) == nil)
                try await manager.installFromMarket(entry, directory: remote, hostBuild: 24, session: session)
                let item = manager.store.items.first { $0.id == entry.id }!
                precondition(!item.filesAllowed && !item.powerAllowed)
                if item.package.manifest.authorWindow {
                    _ = try manager.store.verifiedApplication(for: item.package)
                }
                print("PASS native market download, install and initial permissions:", entry.filename)
            }
            return
        }
        let market = try PluginMarket.load(directory: source, key: manager.store.officialKey)
        precondition(market.entries.map(\.id) == [PluginManifest.pdfID, PluginManifest.keepAwakeID])
        let pdf = market.entries[0], awake = market.entries[1]
        for entry in market.entries {
            let release = try PluginPackage.read(source.appendingPathComponent(entry.filename))
            let manifest = release.manifest
            precondition(release.packageSize == entry.size)
            precondition(manifest.name == entry.name && manifest.summary == entry.summary)
            precondition(manifest.displaySummary == entry.localized(entry.summary))
        }
        precondition(manager.store.items.isEmpty && manager.sample == nil)
        let remote = try PluginMarket.onlineDirectory("https://market.example/plugins/catalog.json")
        precondition(remote.path == "/plugins")
        precondition((try? PluginMarket.onlineDirectory("http://market.example")) == nil)
        MarketFixtureProtocol.directory = source
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [MarketFixtureProtocol.self]
        let session = URLSession(configuration: config)
        defer { session.invalidateAndCancel() }
        let online = try await PluginMarket.fetch(directory: remote, key: manager.store.officialKey, session: session)
        let onlineManager = PluginManager(directory: root.appendingPathComponent("online"))
        precondition(online.entries.count == 2 && onlineManager.store.items.isEmpty)
        for entry in online.entries {
            try await onlineManager.installFromMarket(entry, directory: remote, hostBuild: 14, session: session)
        }
        let window = onlineManager.store.items.first { $0.package.manifest.isWindow }!
        _ = try onlineManager.store.verifiedApplication(for: window.package)
        precondition(onlineManager.sample?.manifest.program != nil)
        print("PASS HTTPS catalog and on-demand installation of both verified packages (fixture transport)")
        var personal = try PluginPackage.read(source.appendingPathComponent(awake.filename)).manifest
        personal.authorName = "Studio A"
        let authorKey = Curve25519.Signing.PrivateKey()
        personal.summary = ["en": "Author copy", "zh-Hans": "作者填写的描述"]
        let signed = try PluginPackage.decode(PluginPackage.sign(personal, with: authorKey))
        precondition(signed.authorName(officialKey: manager.store.officialKey) == "Studio A")
        precondition(signed.manifest.displaySummary == awake.localized(personal.summary!))
        for invalid: [String: String]? in [nil, ["en": "English only"], ["en": " ", "zh-Hans": "描述"],
                                          ["en": String(repeating: "a", count: 241), "zh-Hans": "描述"]] {
            personal.summary = invalid
            do { _ = try PluginPackage.sign(personal, with: authorKey); fatalError("Signed an invalid description") }
            catch PluginError.summary {}
        }
        precondition(pdf.state(installed: nil, host: 11) == .install)
        try await manager.installFromMarket(pdf, directory: source, hostBuild: 11)
        let pdfItem = manager.store.items.first { $0.id == pdf.id }!
        precondition(pdfItem.requestedAccess == [.files] && !pdfItem.allows(.files))
        try manager.setFileAccess(pdf.id, true)
        precondition(manager.store.items.first { $0.id == pdf.id }!.allows(.files))
        try manager.setFileAccess(pdf.id, false)
        let app = try manager.store.verifiedApplication(for: manager.store.items[0].package)
        precondition(FileManager.default.fileExists(atPath: app.path))
        precondition(pdf.state(installed: pdf.build, host: 11) == .installed)
        let older = try PluginPackage.read(URL(fileURLWithPath: CommandLine.arguments[2]))
        try await manager.installFromPanel(older)
        let olderItem = manager.store.items.first { $0.id == older.id }!
        precondition(olderItem.requestedAccess == [.power] && !olderItem.allows(.power))
        try manager.store.setEnabled(older.id, false)
        try manager.store.setPowerAllowed(older.id, true)
        precondition(awake.state(installed: older.manifest.build, host: 11) == .update)
        try await manager.installFromMarket(awake, directory: source, hostBuild: 11)
        let installed = manager.store.items.first { $0.id == awake.id }!
        precondition(installed.package.manifest.build == awake.build && !installed.enabled && installed.powerAllowed)
        precondition(installed.requestedAccess == [.power] && installed.allows(.power))
        try manager.setPowerAllowed(awake.id, false)
        let reopened = PluginManager(directory: root)
        precondition(reopened.store.items.first { $0.id == pdf.id }?.package.packageSize == pdf.size)
        precondition(reopened.store.items.allSatisfy { item in item.requestedAccess.allSatisfy { !item.allows($0) } })
        precondition(awake.state(installed: awake.build + 1, host: 11) == .installed)
        // A current version never asks for a downgrade. A fresh install still needs a compatible host.
        precondition(pdf.state(installed: nil, host: 8) == .incompatible)
        let damaged = root.appendingPathComponent("damaged")
        try FileManager.default.createDirectory(at: damaged, withIntermediateDirectories: true)
        let receipt = try Data(contentsOf: source.appendingPathComponent("catalog.json"))
        try Data(receipt.dropLast(2)).write(to: damaged.appendingPathComponent("catalog.json"))
        do { _ = try PluginMarket.load(directory: damaged, key: manager.store.officialKey); fatalError("Accepted damaged catalog") }
        catch MarketError.catalog {}
        let wrongKey = Curve25519.Signing.PrivateKey().publicKey.rawRepresentation
        do { _ = try PluginMarket.load(directory: source, key: wrongKey); fatalError("Accepted wrong catalog signature") }
        catch MarketError.catalog {}
        try receipt.write(to: damaged.appendingPathComponent("catalog.json"))
        var bytes = try Data(contentsOf: source.appendingPathComponent(awake.filename))
        bytes[bytes.count - 1] ^= 1
        try bytes.write(to: damaged.appendingPathComponent(awake.filename))
        let fresh = PluginManager(directory: root.appendingPathComponent("fresh"))
        do { try await fresh.installFromMarket(awake, directory: damaged, hostBuild: 11); fatalError("Accepted damaged package") }
        catch { precondition(fresh.store.items.isEmpty && !fresh.installing) }
        try await fresh.installFromMarket(awake, directory: source, hostBuild: 11)
        precondition(fresh.store.items.count == 1 && !fresh.store.items[0].powerAllowed)
        if CommandLine.arguments.count > 3 {
            let updateDirectory = URL(fileURLWithPath: CommandLine.arguments[3])
            let updated = try PluginMarket.load(directory: updateDirectory, key: manager.store.officialKey)
            let newer = updated.entries.first { $0.id == pdf.id }!
            precondition(newer.state(installed: pdf.build, host: 11) == .update)
            try manager.setFileAccess(pdf.id, true)
            try await manager.installFromMarket(newer, directory: updateDirectory, hostBuild: 11)
            let result = manager.store.items.first { $0.id == pdf.id }!
            precondition(result.package.manifest.build == newer.build && result.filesAllowed)
            _ = try manager.store.verifiedApplication(for: result.package)
            print("PASS PDF market update with previous authorization")
        }
        print("PASS local market listing, single-click PDF installation, offline import, Keep Awake update and state preservation")
    }
}
