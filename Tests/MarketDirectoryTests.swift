import Foundation
import CryptoKit

private final class CatalogServer: URLProtocol {
    static var responseData = Data()
    static var status = 200
    static var urls: [URL] = []
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
        let url = request.url!
        Self.urls.append(url)
        let response = HTTPURLResponse(url: url, statusCode: Self.status, httpVersion: nil, headerFields: nil)!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Self.responseData)
        client?.urlProtocolDidFinishLoading(self)
    }
    override func stopLoading() {}
}

@main
struct MarketDirectoryTests {
    static func verifyPlatformFiltering() throws {
        let key = Curve25519.Signing.PrivateKey()
        let publicKey = key.publicKey.rawRepresentation
        func row(_ name: String, _ platform: String?, _ action: String?) -> MarketEntry {
            MarketEntry(id: UUID().uuidString.lowercased(), name: ["en": name, "zh-Hans": name],
                        summary: ["en": "office", "zh-Hans": "办公"], build: 1, minimumHostBuild: 24,
                        filename: "test.phk", size: 100, sha256: String(repeating: "a", count: 64),
                        receiptSHA256: String(repeating: "b", count: 64), authorKey: publicKey,
                        authorName: "Author", action: action, platform: platform)
        }
        let entries = [row("Mac", "macos", "native.window"), row("Windows", "windows", "native.window"),
                       row("Web", "web", nil), row("Old Mac", nil, "native.toggle"), row("Old Web", nil, nil)]
        func signed(_ entries: [MarketEntry]) throws -> Data {
            let data = try JSONEncoder().encode(PluginMarket(schema: 1, entries: entries))
            return try JSONEncoder().encode(["catalog": data, "signature": key.signature(for: data)])
        }
        let envelope = try signed(entries)
        for (client, expected) in [(MarketClient.macOS, ["Mac", "Web", "Old Mac", "Old Web"]),
                                   (MarketClient(os: "windows", supportsWeb: false), ["Windows"]),
                                   (MarketClient(os: "windows", supportsWeb: true), ["Windows", "Web", "Old Web"])] {
            let list = try PluginMarket.decode(envelope, key: publicKey, client: client).entries
            precondition(list.map { $0.name["en"]! } == expected)
            precondition(list.filter { $0.matches("office") }.count == expected.count)
            precondition(list.filter { $0.matches(client.os == "macos" ? "Windows" : "Old Mac") }.isEmpty)
        }
        let foreignOnly = try PluginMarket.decode(signed([entries[1]]), key: publicKey, client: .macOS)
        precondition(foreignOnly.entries.isEmpty)
        do {
            _ = try PluginMarket.decode(envelope, key: Curve25519.Signing.PrivateKey().publicKey.rawRepresentation, client: .macOS)
            fatalError("Accepted untrusted market")
        } catch MarketError.catalog {}
    }

    static func main() async throws {
        try verifyPlatformFiltering()
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [CatalogServer.self]
        let session = URLSession(configuration: config)
        defer { session.invalidateAndCancel() }
        func fetch() async throws -> PluginMarket {
            try await PluginMarket.fetch(directory: PluginMarket.storeDirectory, key: PluginManager.samplePublisher, session: session)
        }
        let entry = MarketEntry(id: UUID().uuidString.lowercased(), name: ["en": "PDF Tools", "zh-Hans": "文档工具"],
                                summary: ["en": "Convert documents offline", "zh-Hans": "离线转换"],
                                build: 4, minimumHostBuild: 20, filename: "tool.phk", size: 1200,
                                sha256: "", receiptSHA256: "", authorName: "Test Author")
        precondition(entry.matches("  ｐｄｆ   转换 AUTHOR "))
        precondition(entry.matches("DOcu") && entry.matches(""))
        precondition(!entry.matches("PDF missing"))
        precondition(entry.iconURL.path == PluginMarket.storeDirectory.appending(path: entry.id + "/icon.png").path && entry.iconURL.query == "build=4")
        precondition(entry.displayVersion == "4")
        var versioned = entry
        versioned.version = "1.2.3"
        precondition(versioned.displayVersion == "1.2.3")
        CatalogServer.responseData = try Data(contentsOf: URL(fileURLWithPath: "Tests/Fixtures/NiuMaStore-empty.json"))
        let market = try await fetch()
        precondition(market.entries.isEmpty)
        precondition(CatalogServer.urls.map(\.absoluteString) == ["https://raw.githubusercontent.com/leoyaobo-bot/NiuMaStore/main/apps/catalog.json"])
        CatalogServer.responseData = Data("{}".utf8)
        do { _ = try await fetch(); fatalError("Accepted invalid catalog") } catch MarketError.catalog {}
        CatalogServer.status = 404
        do { _ = try await fetch(); fatalError("Treated a missing market as empty") } catch MarketError.response {}
        if CommandLine.arguments.contains("--live") {
            let live = try await PluginMarket.fetch(directory: PluginMarket.storeDirectory, key: PluginManager.samplePublisher)
            print("Verified live NiuMaStore catalog: \(live.entries.count) entries")
        }
        print("Verified dedicated catalog URL, signed empty market, invalid catalog and unavailable market")
    }
}
