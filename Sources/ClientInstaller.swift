import Foundation
import Darwin

/// Keep the running bundle intact until its verified replacement is on the same volume.
struct ClientInstaller {
    enum Failure: Error {
        case location, changed, invalidApp, mount, copy, launch, rollback(URL)
    }

    let destination: URL
    private let directory: URL
    let replacement: URL

    static func info(at app: URL) throws -> [String: Any] {
        let data = try Data(contentsOf: app.appendingPathComponent("Contents/Info.plist"))
        guard let info = try PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any] else {
            throw Failure.invalidApp
        }
        return info
    }

    private static func run(_ path: String, _ arguments: [String]) throws {
        let task = Process()
        task.executableURL = URL(fileURLWithPath: path)
        task.arguments = arguments
        task.standardInput = FileHandle.nullDevice
        try task.run()
        task.waitUntilExit()
        guard task.terminationStatus == 0 else { throw Failure.invalidApp }
    }

    static func stage(image: URL, release: ClientRelease, destination: URL, channel: String, installed: Int) throws -> Self {
        let fm = FileManager.default
        let parent = destination.deletingLastPathComponent()
        let current = try info(at: destination)
        guard destination.pathExtension == "app",
              !destination.pathComponents.contains("AppTranslocation"),
              try destination.resourceValues(forKeys: [.volumeIsReadOnlyKey, .isSymbolicLinkKey]).volumeIsReadOnly == false,
              try destination.resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink == false,
              fm.isWritableFile(atPath: parent.path) else { throw Failure.location }
        guard current["CFBundleVersion"] as? String == String(installed), installed < release.build else { throw Failure.changed }

        let dir = parent.appendingPathComponent(".happyhorse-update-" + UUID().uuidString)
        do { try fm.createDirectory(at: dir, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700]) }
        catch { throw Failure.location }
        let staged = dir.appendingPathComponent("replacement.app")
        let mount = fm.temporaryDirectory.appendingPathComponent("happyhorse-volume-" + UUID().uuidString)
        do {
            try fm.createDirectory(at: mount, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
            do { try run("/usr/bin/hdiutil", ["attach", "-quiet", "-readonly", "-nobrowse", "-noautoopen", "-mountpoint", mount.path, image.path]) }
            catch { _ = rmdir(mount.path); throw Failure.mount }
            defer {
                if (try? run("/usr/bin/hdiutil", ["detach", "-quiet", mount.path])) != nil {
                    _ = rmdir(mount.path)
                }
            }
            let source = mount.appendingPathComponent("快乐马.app")
            guard try source.resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink == false else { throw Failure.invalidApp }
            do { try run("/usr/bin/ditto", [source.path, staged.path]) } catch { throw Failure.copy }
            try run("/usr/bin/codesign", ["--verify", "--deep", "--strict", staged.path])
            let metadata = try info(at: staged)
            guard metadata["CFBundleIdentifier"] as? String == "local.niuma.prototype",
                  current["CFBundleIdentifier"] as? String == metadata["CFBundleIdentifier"] as? String,
                  metadata["ClientUpdateChannel"] as? String == channel,
                  metadata["CFBundleExecutable"] as? String == "NiuMa",
                  metadata["CFBundleVersion"] as? String == String(release.build),
                  metadata["CFBundleShortVersionString"] as? String == release.version else { throw Failure.invalidApp }
            return Self(destination: destination, directory: dir, replacement: staged)
        } catch {
            try? fm.removeItem(at: dir)
            throw error
        }
    }

    func swap() throws {
        guard renamex_np(destination.path, replacement.path, UInt32(RENAME_SWAP)) == 0 else { throw Failure.location }
    }

    func clean() { try? FileManager.default.removeItem(at: directory) }
}
