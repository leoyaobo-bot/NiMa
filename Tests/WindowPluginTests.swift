import Foundation
import AppKit
import CryptoKit
import CoreGraphics

@main
struct WindowPluginTests {
    @MainActor static func main() async throws {
        let package = try PluginPackage.read(URL(fileURLWithPath: CommandLine.arguments[1]))
        let directory = URL(fileURLWithPath: CommandLine.arguments[2])
        let store = PluginStore(directory: directory, officialKey: PluginManager.samplePublisher)
        guard !store.items.contains(where: { $0.id == package.id }) else { fatalError("Expected a fresh installation") }
        guard let source = package.payloadURL else { fatalError("Expected an external package") }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let truncated = directory.appendingPathComponent("incomplete.hhplugin")
        let input = try FileHandle(forReadingFrom: source)
        try (input.read(upToCount: package.bytes.count + 24) ?? Data()).write(to: truncated)
        try input.close()
        do { try store.install(PluginPackage.read(truncated)); fatalError("Accepted incomplete payload") }
        catch PluginError.invalid {}
        try FileManager.default.removeItem(at: truncated)
        precondition(store.items.isEmpty)
        let uiManager = PluginManager(directory: directory)
        try await uiManager.installFromPanel(package)
        let installed = PluginStore(directory: directory, officialKey: PluginManager.samplePublisher)
        guard let item = installed.items.first(where: { $0.id == package.id }), item.enabled else { fatalError("Missing window plugin") }
        let app = try installed.verifiedApplication(for: item.package)
        precondition(item.package.bytes.count <= PluginPackage.sizeLimit)
        if package.manifest.authorWindow {
            precondition(package.publisher != PluginManager.samplePublisher)
            precondition(item.requestedAccess == [.native] && !item.filesAllowed)
            do { try installed.validateInstall(package); fatalError("Reinstalled the same build") }
            catch PluginError.version {}
            var newer = package.manifest
            newer.build += 1
            let other = try PluginPackage.decode(PluginPackage.sign(newer, with: Curve25519.Signing.PrivateKey()))
            do { try installed.validateInstall(other); fatalError("Changed the owner during an update") }
            catch PluginError.publisher {}
            let damaged = directory.appendingPathComponent("damaged.phk")
            try FileManager.default.copyItem(at: source, to: damaged)
            let output = try FileHandle(forUpdating: damaged)
            guard let archive = try WindowArchive.open(output) else { fatalError("Missing window member") }
            try output.seek(toOffset: archive.payloadEnd - 1)
            let byte = try output.read(upToCount: 1)!.first!
            try output.seek(toOffset: archive.payloadEnd - 1)
            try output.write(contentsOf: Data([byte ^ 1]))
            try output.close()
            let fresh = PluginStore(directory: directory.appendingPathComponent("negative"), officialKey: PluginManager.samplePublisher)
            do { try fresh.install(PluginPackage.read(damaged)); fatalError("Installed a modified payload") }
            catch PluginError.invalid {}
            precondition(fresh.items.isEmpty)
            try FileManager.default.removeItem(at: damaged)
        }
        if CommandLine.arguments.contains("--check-window") {
            let manager = PluginManager(directory: directory)
            do {
                try await manager.openApplication(package.id)
                fatalError("Opened before permission was granted")
            } catch PluginError.fileAccess {}
            try manager.setFileAccess(package.id, true)
            let bundleID = "local.niuma.plugin." + package.id
            precondition(NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).isEmpty)
            try await manager.openApplication(package.id)
            guard let process = NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).first,
                  process.bundleURL?.resolvingSymlinksInPath().path == app.resolvingSymlinksInPath().path
            else { fatalError("Wrong application launched") }
            var visible = false
            for _ in 0..<40 {
                let windows = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String:Any]] ?? []
                visible = windows.contains { w in
                    guard w[kCGWindowOwnerPID as String] as? Int32 == process.processIdentifier,
                          w[kCGWindowLayer as String] as? Int == 0,
                          let bounds = w[kCGWindowBounds as String] as? [String: NSNumber]
                    else { return false }
                    return (bounds["Width"]?.intValue ?? 0) >= 800 && (bounds["Height"]?.intValue ?? 0) >= 500
                }
                if visible { break }
                try await Task.sleep(for: .milliseconds(100))
            }
            defer { if !process.isTerminated { process.terminate() } }
            precondition(visible, "Plugin process has no visible PDF window")
            try await manager.openApplication(package.id)
            precondition(NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).count == 1)
            do { try manager.remove(package.id); fatalError("Removed open tool") } catch PluginError.windowOpen {}
            process.terminate()
            for _ in 0..<40 where !process.isTerminated { try await Task.sleep(for: .milliseconds(100)) }
            guard process.isTerminated else { fatalError("Tool did not quit") }
            try manager.remove(package.id)
            precondition(!FileManager.default.fileExists(atPath: app.path))
            print("Verified permission, visible plugin window, reopen, close and uninstall")
        } else {
            print(app.path)
        }
    }
}
