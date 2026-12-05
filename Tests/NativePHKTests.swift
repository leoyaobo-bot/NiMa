import Foundation
import IOKit.pwr_mgt

@main
struct NativePHKTests {
    static func holdsAssertion(_ pid: Int32, type: String) -> Bool {
        var result: Unmanaged<CFDictionary>?
        guard IOPMCopyAssertionsByProcess(&result) == kIOReturnSuccess,
              let map = result?.takeRetainedValue() as NSDictionary?,
              let entries = map[NSNumber(value: pid)] as? [[String: Any]] else { return false }
        return entries.contains { ($0["AssertName"] as? String) == "Independent focus session" && ($0["AssertType"] as? String) == type }
    }

    @MainActor static func main() async throws {
        let root = URL(fileURLWithPath: CommandLine.arguments[1])
        let manager = PluginManager(directory: root.appendingPathComponent("test-store"))
        let focus = try PluginPackage.read(root.appendingPathComponent("Focus.phk"))
        let idle = try PluginPackage.read(root.appendingPathComponent("Idle.phk"))
        precondition(manager.store.items.isEmpty && manager.sample == nil)
        precondition(focus.publisher != PluginManager.samplePublisher)
        try await manager.installFromPanel(focus)
        try await manager.installFromPanel(idle)
        let denied = try PluginPackage.read(root.appendingPathComponent("Denied.phk"))
        try await manager.installFromPanel(denied)
        do {
            try await manager.toggle(denied.id, on: true)
            fatalError("Undeclared power access succeeded")
        } catch PluginError.worker {}
        try manager.remove(denied.id)
        do {
            try await manager.toggle(focus.id, on: true)
            fatalError("Power access was not granted")
        } catch PluginError.permission {}
        try await manager.toggle(idle.id, on: true)
        precondition(manager.active(idle.id))
        try await manager.toggle(idle.id, on: false)
        try manager.setPowerAllowed(focus.id, true)
        let pending = Task { try await manager.toggle(focus.id, on: true) }
        for _ in 0..<50 where !manager.starting(focus.id) { try await Task.sleep(for: .milliseconds(20)) }
        precondition(manager.starting(focus.id) && !manager.active(focus.id))
        try manager.setPowerAllowed(focus.id, false)
        do { try await pending.value; fatalError("Revoked worker completed startup") }
        catch is CancellationError {}
        precondition(!manager.starting(focus.id) && !manager.active(focus.id))
        try manager.setPowerAllowed(focus.id, true)
        try await manager.toggle(focus.id, on: true)
        let pid = manager.workerPID(focus.id)!
        for _ in 0..<60 where !holdsAssertion(pid, type: "PreventUserIdleSystemSleep") {
            try await Task.sleep(for: .milliseconds(50))
        }
        precondition(holdsAssertion(pid, type: "PreventUserIdleSystemSleep"))
        precondition(!holdsAssertion(pid, type: "PreventUserIdleDisplaySleep"))
        try manager.setPowerAllowed(focus.id, false)
        precondition(!manager.active(focus.id) && kill(pid, 0) != 0)
        try manager.remove(focus.id)
        try manager.remove(idle.id)
        print("PASS: independent Swift packages, no official component, consent, system-only power assertion, release and removal")
    }
}
