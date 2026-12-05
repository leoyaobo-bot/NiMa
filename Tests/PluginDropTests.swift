import Foundation
import CryptoKit

@main
struct PluginDropTests {
    @MainActor static func main() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let file = root.appendingPathComponent("Test.PHK")
        try FileManager.default.copyItem(at: URL(fileURLWithPath: CommandLine.arguments[1]), to: file)
        let folder = root.appendingPathComponent("folder.phk")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
        let invalid = root.appendingPathComponent("invalid.phk")
        try Data("invalid package".utf8).write(to: invalid)
        for urls in [[], [file, file], [folder], [URL(string: "https://example.org/a.phk")!],
                     [root.appendingPathComponent("document.pdf")], [invalid]] {
            do { _ = try PluginPackage.readDropped(urls); fatalError("Accepted invalid drop") }
            catch {}
        }
        let package = try PluginPackage.readDropped([file])
        // Use the same signed, zipped receipt with both file-picker and drag-and-drop readers.
        let signer = Curve25519.Signing.PrivateKey()
        var manifest: [String: Any] = [
            "id": UUID().uuidString.lowercased(), "build": 1, "format": 4, "action": "web.offline",
            "name": ["en": "Sample", "zh-Hans": "示例"], "summary": ["en": "Offline", "zh-Hans": "离线"],
            "authorName": "Tester", "permissions": [], "html": "<p>OK</p>"
        ]
        let fixture = root.appendingPathComponent("Platform.phk")
        func writeFixture(platform: String, validSignature: Bool = true) throws {
            manifest["platform"] = platform
            let bytes = try JSONSerialization.data(withJSONObject: manifest)
            let receipt = PluginPackage.Envelope(manifest: bytes, publicKey: signer.publicKey.rawRepresentation,
                                                 signature: try signer.signature(for: validSignature ? bytes : Data()))
            try JSONEncoder().encode(receipt).write(to: root.appendingPathComponent("plugin.json"))
            if FileManager.default.fileExists(atPath: fixture.path) { try FileManager.default.removeItem(at: fixture) }
            let zip = Process()
            zip.executableURL = URL(fileURLWithPath: "/usr/bin/zip")
            zip.currentDirectoryURL = root
            zip.arguments = ["-q", "-X", fixture.lastPathComponent, "plugin.json"]
            try zip.run()
            zip.waitUntilExit()
            precondition(zip.terminationStatus == 0)
        }
        for read in [PluginPackage.read, { try PluginPackage.readDropped([$0]) }] {
            try writeFixture(platform: "windows")
            do { _ = try read(fixture); fatalError("Accepted Windows-only package on Mac") }
            catch MarketError.platform {}
            try writeFixture(platform: "windows", validSignature: false)
            do { _ = try read(fixture); fatalError("Accepted invalid signature") }
            catch PluginError.invalid {}
            try writeFixture(platform: "macos")
            do { _ = try read(fixture); fatalError("Accepted target contradicting the signed runtime") }
            catch PluginError.invalid {}
            try writeFixture(platform: "web")
            let matching = try read(fixture)
            precondition(matching.manifest.action == "web.offline")
        }
        let storeDirectory = root.appendingPathComponent("Plugins")
        let manager = PluginManager(directory: storeDirectory)
        try manager.store.validateInstall(package)
        precondition(manager.store.items.isEmpty)
        try await manager.installFromPanel(package)
        precondition(PluginManager(directory: storeDirectory).store.items.first?.id == package.id)
        print("Single local PHK, invalid drops, pre-install review and confirmed installation passed")
    }
}
