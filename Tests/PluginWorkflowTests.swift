import Foundation
import CryptoKit
import IOKit.pwr_mgt

@main
struct PluginWorkflowTests {
    @MainActor static func main() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let files = CommandLine.arguments.dropFirst().map { URL(fileURLWithPath: $0) }
        let packages = try files.map(PluginPackage.read)
        let legacy = packages[0], first = packages[1], update = packages[2]
        precondition(legacy.manifest.format == 1 && first.manifest.format == 2)
        precondition(first.id == update.id && update.manifest.build > first.manifest.build)
        precondition(first.manifest.program != update.manifest.program)
        let oldFile = root.appendingPathComponent("installed-v1.json")
        let oldBytes = try JSONSerialization.data(withJSONObject: [["bytes": legacy.bytes.base64EncodedString(), "enabled": true]])
        try oldBytes.write(to: oldFile)
        let manager = PluginManager(directory: root)
        // Also exercise a standalone package installation with NO bundled example to fall back on.
        let standalone = PluginManager(directory: root.appendingPathComponent("bare"))
        try standalone.install(first)
        precondition(!standalone.active(first.id))
        try await standalone.toggle(first.id, on: true)
        try checkPower(standalone, package: first)
        try await standalone.toggle(first.id, on: false)
        precondition(!standalone.active(first.id))
        try standalone.setPowerAllowed(first.id, false)
        try standalone.install(update)
        let restarted = PluginManager(directory: root.appendingPathComponent("bare"))
        do {
            try await restarted.toggle(first.id, on: true)
            fatalError("Revoked power access was enabled again")
        } catch PluginError.permission {}
        precondition(!restarted.active(first.id))

        let hostPID = getpid()
        precondition(manager.store.items.first?.package.manifest.format == 1)
        try await expectFailure { try await manager.toggle(legacy.id, on: true) }
        try manager.setPowerAllowed(legacy.id, true)
        try await expectFailure { try await manager.toggle(legacy.id, on: true) }
        try manager.install(first)
        try await manager.toggle(first.id, on: true)
        try checkPower(manager, package: first)
        try await expectFailure { try manager.install(update) }
        try await manager.toggle(first.id, on: false)
        try manager.install(update)
        try await manager.toggle(update.id, on: true)
        try checkPower(manager, package: update)
        try manager.setPowerAllowed(update.id, false)
        precondition(!manager.active(update.id))
        try await expectFailure { try await manager.toggle(update.id, on: true) }
        let reader = PluginManager(directory: root)
        precondition(reader.store.items.first?.powerAllowed == false)
        try await expectFailure { try manager.install(first) }

        let key = Curve25519.Signing.PrivateKey()
        var altered = update.manifest
        altered.id = UUID().uuidString
        let unsignedPublisher = try PluginPackage.decode(PluginPackage.sign(altered, with: key))
        try await expectFailure { try manager.install(unsignedPublisher) }
        var damaged = try JSONSerialization.jsonObject(with: first.bytes) as! [String: Any]
        damaged["manifest"] = try JSONEncoder().encode(altered).base64EncodedString()
        try await expectFailure { _ = try PluginPackage.decode(JSONSerialization.data(withJSONObject: damaged)) }

        var personalDescription = first.manifest
        personalDescription.summary = ["zh-Hans": "测试描述", "en": "Test description"]
        personalDescription.review = first.bytes
        personalDescription.id = UUID().uuidString
        let personal = try PluginPackage.decode(PluginPackage.sign(personalDescription, with: key))
        try manager.install(personal)
        try await expectFailure { try reader.remove(update.id) }
        precondition(reader.store.items.contains { $0.id == personal.id })
        precondition(!manager.active(personal.id))
        try await manager.toggle(personal.id, on: true)
        let oldPID = manager.workerPID(personal.id)!
        try manager.enable(personal.id, on: false)
        precondition(!manager.active(personal.id) && kill(oldPID, 0) != 0)
        try manager.enable(personal.id, on: true)
        try await manager.toggle(personal.id, on: true)
        let uninstallPID = manager.workerPID(personal.id)!
        try manager.remove(personal.id)
        precondition(kill(uninstallPID, 0) != 0)
        try manager.remove(update.id)
        precondition(manager.store.items.isEmpty && hostPID == getpid())
        let preserved = try Data(contentsOf: oldFile)
        precondition(preserved == oldBytes)
        print("PASS: host PID \(hostPID) stayed alive through signed native installation, upgrade, permission revocation and uninstall.")
    }

    static func checkPower(_ manager: PluginManager, package: PluginPackage) throws {
        guard let pid = manager.workerPID(package.id) else { fatalError("Worker never started") }
        let label = "Happy Horse: Keep Awake plugin build " + String(package.manifest.build)
        for _ in 0..<50 {
            var result: Unmanaged<CFDictionary>?
            if IOPMCopyAssertionsByProcess(&result) == kIOReturnSuccess,
               let byPID = result?.takeRetainedValue() as NSDictionary?,
               let entries = byPID[NSNumber(value: pid)] as? [[String: Any]] {
                let types = Set(entries.filter { $0["AssertName"] as? String == label }
                    .compactMap { $0["AssertType"] as? String })
                if types == ["PreventUserIdleSystemSleep", "PreventUserIdleDisplaySleep"] {
                    print("Verified worker PID \(pid) owns both assertions for plugin build \(package.manifest.build)")
                    return
                }
            }
            usleep(20_000)
        }
        fatalError("Missing system or display assertion for worker PID \(pid)")
    }

    @MainActor static func expectFailure(_ operation: () async throws -> Void) async throws {
        do { try await operation() } catch { return }
        fatalError("Operation unexpectedly succeeded")
    }
}
