import AppKit
import CryptoKit

// Arguments: isolated install directory and three signed versions of one test tool.
// Diagnostic versions 1 and 3 publish Cache/ready and own a long-running child.
// Version 2 is the exact distribution package with no diagnostics.
@main struct ManagedWindowTests {
    @MainActor static func main() async throws {
        _ = NSApplication.shared
        let args = CommandLine.arguments.dropFirst().map { URL(fileURLWithPath: $0) }
        let suite = "test." + UUID().uuidString
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let manager = PluginManager(directory: args[0], defaults: defaults)
        let store = manager.store, fm = FileManager.default
        precondition(store.items.isEmpty)
        let first = try PluginPackage.read(args[1])
        let root = store.managedRoot(first)
        let ready = root.appendingPathComponent("Cache/ready")
        let id = first.id
        func apps() -> [NSRunningApplication] {
            NSRunningApplication.runningApplications(withBundleIdentifier: "local.niuma.plugin." + id)
        }
        precondition(apps().isEmpty)
        var output: URL?
        var digest: SHA256.Digest?
        var child: pid_t = 0
        for n in 1...3 {
            let package = try PluginPackage.read(args[n])
            precondition(package.id == id && package.manifest.managedWindow == "1")
            try await manager.installFromPanel(package)
            if child != 0 { precondition(kill(child, 0) != 0 && errno == ESRCH); child = 0 }
            if n == 1 { try manager.setFileAccess(id, true) }
            precondition(store.items[0].filesAllowed)
            try? fm.removeItem(at: ready)
            try await manager.openApplication(id)
            let app = apps().first!
            try await manager.openApplication(id)
            precondition(apps().count == 1 && app.activationPolicy == .accessory)
            let windows = CGWindowListCopyWindowInfo(.optionAll, kCGNullWindowID) as! [[String:Any]]
            precondition(!windows.contains {
                $0[kCGWindowOwnerPID as String] as? pid_t == app.processIdentifier &&
                $0[kCGWindowLayer as String] as? Int == NSWindow.Level.statusBar.rawValue
            })
            print("Version", n, "accessory, single instance, no status window"); fflush(stdout)
            if n == 2 {
                try await manager.changeEnabled(store.items[0], on: false)
                precondition(apps().isEmpty)
                try await manager.changeEnabled(store.items[0], on: true)
                continue
            }
            for _ in 0..<150 {
                if fm.fileExists(atPath: ready.path) {
                    var ids = [pid_t](repeating: 0, count: 64)
                    _ = ids.withUnsafeMutableBytes { proc_listchildpids(app.processIdentifier, $0.baseAddress, Int32($0.count)) }
                    if ids[0] > 0 { child = ids[0]; break }
                }
                try await Task.sleep(for: .milliseconds(100))
            }
            precondition(child > 0)
            let folder = try String(contentsOf: ready, encoding: .utf8)
            if n == 1 {
                output = URL(fileURLWithPath: folder).appendingPathComponent(try fm.contentsOfDirectory(atPath: folder).first { !$0.hasPrefix(".") }!)
                digest = SHA256.hash(data: try Data(contentsOf: output!))
            }
            precondition(folder == output!.deletingLastPathComponent().path)
            print("Restored destination", folder, "live child", child); fflush(stdout)
            if n == 1 && args.count == 5 {
                // Seed settings from the real model, then exercise both uninstrumented packages.
                try await manager.uninstall(store.items[0], keepData: true)
                precondition(kill(child, 0) != 0 && errno == ESRCH)
                child = 0
                try await manager.installFromPanel(PluginPackage.read(args[4]))
                try manager.setFileAccess(id, true)
                try await manager.openApplication(id)
                precondition(apps().count == 1 && apps().first!.activationPolicy == .accessory)
                print("Opened distribution version 1 for in-place update"); fflush(stdout)
            }
        }
        try await manager.uninstall(store.items[0], keepData: true)
        precondition(apps().isEmpty && kill(child, 0) != 0 && errno == ESRCH)
        let retained = try fm.contentsOfDirectory(atPath: root.path)
        precondition(retained == ["Data"])
        try await manager.installFromPanel(PluginPackage.read(args[2]))
        let cache = root.appendingPathComponent("Cache")
        try fm.createSymbolicLink(at: cache, withDestinationURL: output!.deletingLastPathComponent())
        do { try await manager.uninstall(store.items[0]); fatalError("Unsafe path") }
        catch PluginError.storage {}
        try fm.removeItem(at: cache)
        try await manager.uninstall(store.items[0])
        let remaining = try fm.contentsOfDirectory(atPath: store.applicationURL(first).deletingLastPathComponent().path)
        let saved = SHA256.hash(data: try Data(contentsOf: output!))
        precondition(saved == digest && remaining.isEmpty && !fm.fileExists(atPath: root.path))
        print("Removed children, bundles, caches and settings. Export unchanged:", saved)
    }
}
