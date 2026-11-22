import Foundation
import CryptoKit

@main
struct PluginMarketTests {
    @MainActor static func main() async throws {
        let source = URL(fileURLWithPath: CommandLine.arguments[1])
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let manager = PluginManager(directory: root, sampleURL: nil, windowURL: nil)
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
        let reopened = PluginManager(directory: root, sampleURL: nil, windowURL: nil)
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
        let fresh = PluginManager(directory: root.appendingPathComponent("fresh"), sampleURL: nil, windowURL: nil)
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
