import AppKit
import CryptoKit
import Observation

@MainActor @Observable
final class ClientUpdater {
    enum Phase { case idle, checking, ready, unavailable, downloading, installing, restarting, needsRestart, failed }
    static let publicKey = Data(base64Encoded: "uqaMddK8gKoFSksyMOUz3YN8QV543ahXz8pHUeKV9V8=")!
    let installedBuild: Int
    let channel: String
    private(set) var release: ClientRelease?
    private(set) var phase = Phase.idle
    private(set) var failureMessage = ""
    var busy: Bool { phase == .downloading || phase == .installing || phase == .restarting }
    private var cacheKey: String { "verifiedClientFeed.v1." + channel }

    init(installedBuild: Int = PluginMarket.hostBuild, channel: String = Bundle.main.object(forInfoDictionaryKey: "ClientUpdateChannel") as? String ?? "stable") {
        self.installedBuild = installedBuild
        self.channel = channel == "test" ? "test" : "stable"
        if let data = UserDefaults.standard.data(forKey: cacheKey) {
            release = (try? ReleaseFeed.verify(data, channel:self.channel, key:Self.publicKey))?.release
        }
    }

    var status: ClientRelease.Status { release?.status(for: installedBuild) ?? .current }
    var blocksInstallation: Bool { status == .required }

    func check() async {
        guard phase != .checking, phase != .needsRestart, !busy else { return }
        phase = .checking
        do {
            let preferred = RepositorySource.preferred
            let (source, (bytes, feed)) = try await preferred.read { source in
                let file = try await PluginMarket.download(channel + ".json", from: source.channels, limit: 65536, session: .shared)
                defer { try? FileManager.default.removeItem(at: file) }
                let bytes = try Data(contentsOf: file)
                let feed = try ReleaseFeed.verify(bytes, channel: channel, key: Self.publicKey)
                // A delayed mirror must not roll back a newer signed update already seen.
                if let cached = release, let next = feed.release, next.build < cached.build {
                    throw ReleaseFeed.Invalid.manifest
                }
                return (bytes, feed)
            }
            try Task.checkCancellation()
            if preferred == RepositorySource.preferred { source.remember() }
            release = feed.release
            UserDefaults.standard.set(bytes,forKey:cacheKey)
            phase = .ready
        } catch { phase = .unavailable }
    }

    static func verifiedInstaller(_ item: ClientRelease) async throws -> URL {
        guard item.valid else { throw ReleaseFeed.Invalid.manifest }
        let preferred = RepositorySource.preferred
        let (source, file) = try await preferred.read { try await verifiedInstaller(item, from: $0) }
        if preferred == RepositorySource.preferred { source.remember() }
        return file
    }

    private static func verifiedInstaller(_ item: ClientRelease, from source: RepositorySource) async throws -> URL {
        let name = item.downloadURL.lastPathComponent
        let file = try await PluginMarket.download(name, from: source.releaseDirectory(for: item.downloadURL), limit:128 * 1024 * 1024, session: .shared)
        do {
            try await Task.detached(priority: .utility) {
                let bytes = try Data(contentsOf: file, options: .mappedIfSafe)
                let digest = SHA256.hash(data: bytes).map { String(format: "%02x", $0) }.joined()
                guard digest == item.sha256 else { throw ReleaseFeed.Invalid.manifest }
            }.value
            try Task.checkCancellation()
            return file
        } catch {
            try? FileManager.default.removeItem(at: file)
            throw error
        }
    }

    func install(canRestart: () -> Bool, beforeQuit: () -> Void) async {
        guard phase == .ready || phase == .failed || phase == .unavailable || phase == .idle, let item = release, status != .current else { return }
        let busyMessage = L10n.text("请先关闭工具窗口，等待应用安装完成，再试一次。")
        guard canRestart() else { failureMessage = busyMessage; phase = .failed; return }
        let target = Bundle.main.bundleURL.standardizedFileURL
        let build = installedBuild
        let channel = self.channel
        phase = .downloading
        do {
            let file = try await Self.verifiedInstaller(item)
            defer { try? FileManager.default.removeItem(at: file) }
            phase = .installing
            let installer = try await Task.detached(priority: .userInitiated) {
                try ClientInstaller.stage(image: file, release: item, destination: target, channel: channel, installed: build)
            }.value
            var preserveBackup = false
            defer { if !preserveBackup { installer.clean() } }
            guard canRestart() else { failureMessage = busyMessage; phase = .failed; return }
            // Another copy at this path must not update the same running bundle.
            guard !NSRunningApplication.runningApplications(withBundleIdentifier: Bundle.main.bundleIdentifier ?? "").contains(where: {
                $0.processIdentifier != getpid() && $0.bundleURL?.standardizedFileURL == target
            }), try ClientInstaller.info(at: target)["CFBundleVersion"] as? String == String(build) else {
                throw ClientInstaller.Failure.changed
            }
            try installer.swap()
            phase = .restarting
            switch await Self.launchReplacement(at: target) {
            case .started:
                installer.clean()
                try? FileManager.default.removeItem(at: file)
                quitAfterUpdate(beforeQuit: beforeQuit)
            case .rejected:
                do { try installer.swap() }
                catch { preserveBackup = true; throw ClientInstaller.Failure.rollback(installer.replacement) }
                throw ClientInstaller.Failure.launch
            case .unknown:
                // Launch Services can still finish a pending request. Keep the verified new app in place.
                phase = .needsRestart
            }
        } catch {
            switch error {
            case ClientInstaller.Failure.location:
                failureMessage = L10n.text("当前位置无法替换应用。请将快乐马安装到可写入的应用程序文件夹，从那里打开后重试。")
            case ClientInstaller.Failure.changed:
                failureMessage = L10n.text("当前副本已变更或正在多次运行。请退出快乐马后重新打开。")
            case ClientInstaller.Failure.launch:
                failureMessage = L10n.text("新版未能打开，已恢复原版本。")
            case ClientInstaller.Failure.rollback(let backup):
                failureMessage = L10n.text("未能恢复原版本，备份保存在 %@。", backup.path)
            default:
                failureMessage = phase == .downloading ? L10n.text("下载或校验失败，请检查网络并重试。") : L10n.text("无法安装此更新。请检查剩余空间并重试。")
            }
            phase = .failed
        }
    }

    private enum LaunchResult { case started, rejected, unknown }

    private static func launchReplacement(at target: URL) async -> LaunchResult {
        let config = NSWorkspace.OpenConfiguration()
        config.createsNewApplicationInstance = true
        var rejected = false
        let path = target.resolvingSymlinksInPath().path
        NSWorkspace.shared.openApplication(at: target, configuration: config) { _, error in
            Task { @MainActor in rejected = error != nil }
        }
        let clock = ContinuousClock()
        let deadline = clock.now.advanced(by: .seconds(20))
        repeat {
            let running = NSRunningApplication.runningApplications(withBundleIdentifier: "local.niuma.prototype")
            if running.contains(where: {
                $0.processIdentifier != getpid() && !$0.isTerminated && $0.isFinishedLaunching &&
                $0.bundleURL?.resolvingSymlinksInPath().path == path
            }) { return .started }
            if rejected { return .rejected }
            do { try await Task.sleep(for: .milliseconds(150)) } catch { return .unknown }
        } while clock.now < deadline
        return .unknown
    }

    func quitAfterUpdate(beforeQuit: () -> Void) {
        guard phase == .restarting || phase == .needsRestart else { return }
        beforeQuit()
        for parent in NSApp.windows {
            if let sheet = parent.attachedSheet { parent.endSheet(sheet) }
        }
        NSApp.terminate(nil)
        // AppKit may decline termination while a SwiftUI sheet is unwinding.
        // Tool work was checked before handoff and host-owned workers have been stopped.
        exit(EXIT_SUCCESS)
    }

}
