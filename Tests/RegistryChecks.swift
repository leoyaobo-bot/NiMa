import Foundation

@main
struct RegistryChecks {
    static func main() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let store = root.appendingPathComponent("registry.json")
        var registry = try Registry.read(from: store)
        let pdf = root.appendingPathComponent("中文.PDF")
        let png = root.appendingPathComponent("test.png")
        func manifest(_ version: Int) -> Data {
            Data("""
            {"apiVersion":1,"id":"test.fixture","name":"Test","version":\(version),"actions":[
                {"id":"file","title":"Open","extensions":["pdf"],"application":"com.apple.Preview"},
                {"id":"web","title":"Website","website":"https://example.com/"}
            ]}
            """.utf8)
        }
        try registry.install(manifest(1))
        precondition(registry.actions(for: [pdf]).count == 1)
        precondition(registry.actions(for: [pdf, png]).isEmpty)
        precondition(registry.actions(for: []).isEmpty)
        do { try registry.install(manifest(1)); fatalError("Accepted duplicate version") }
        catch RegistryError.version {}
        registry.plugins[0].enabled = false
        try registry.install(manifest(2))
        precondition(registry.actions(for: [pdf]).isEmpty)
        try registry.save(to: store)
        registry = try Registry.read(from: store)
        precondition(registry.plugins[0].version == 2 && registry.plugins[0].enabled == false)
        registry.plugins.removeAll()
        try registry.save(to: store)
        let empty = try Registry.read(from: store)
        precondition(empty.plugins.isEmpty)
        print("Registry checks passed")
    }
}
