import Foundation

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
        let storeDirectory = root.appendingPathComponent("Plugins")
        let manager = PluginManager(directory: storeDirectory)
        try manager.store.validateInstall(package)
        precondition(manager.store.items.isEmpty)
        try await manager.installFromPanel(package)
        precondition(PluginManager(directory: storeDirectory).store.items.first?.id == package.id)
        print("Single local PHK, invalid drops, pre-install review and confirmed installation passed")
    }
}
