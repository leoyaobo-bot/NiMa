import Foundation
import Darwin

/// Lifecycle protocol: emit one R byte after startup; exit on stdin EOF.
/// The host supplies the profile and verifies the publisher before reaching this point.
final class PluginWorker {
    private let process = Process()
    private let control = Pipe()
    private let output = Pipe()
    private let staging: URL
    var isRunning: Bool { process.isRunning }
    var pid: Int32 { process.processIdentifier }

    enum Scope { case reviewed, author(power: Bool) }

    init(program: Data, scope: Scope = .reviewed, didExit: @escaping (PluginWorker) -> Void) throws {
        staging = FileManager.default.temporaryDirectory.resolvingSymlinksInPath()
            .appendingPathComponent("happyhorse-worker-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: staging, withIntermediateDirectories: false,
                                                attributes: [.posixPermissions: 0o700])
        do {
            let file = staging.appendingPathComponent("worker")
            try program.write(to: file)
            try FileManager.default.setAttributes([.posixPermissions: 0o500], ofItemAtPath: file.path)
            // Seatbelt matches canonical paths; Foundation preserves /var on some macOS versions.
            guard let resolved = realpath(file.path, nil) else { throw PluginError.worker }
            let executable = String(cString: resolved)
            free(resolved)
            process.executableURL = URL(fileURLWithPath: "/usr/bin/sandbox-exec")
            process.arguments = ["-D", "WORKER=" + executable, "-p", Self.profile(for: scope), executable]
            process.environment = [:]
            process.currentDirectoryURL = staging
            process.standardInput = control
            process.standardOutput = output
            process.standardError = FileHandle.nullDevice
            process.terminationHandler = { [weak self] _ in
                DispatchQueue.main.async { [weak self] in
                    if let self { didExit(self) }
                }
            }
            try process.run()
        } catch {
            stop()
            try? FileManager.default.removeItem(at: staging)
            throw error
        }
    }

    /// First execution may wait for macOS security assessment before plugin code runs.
    func waitUntilReady() async throws {
        try await Task.detached(priority: .userInitiated) { [output] in
            let deadline = ProcessInfo.processInfo.systemUptime + 30
            var fd = pollfd(fd: output.fileHandleForReading.fileDescriptor, events: Int16(POLLIN), revents: 0)
            while true {
                let milliseconds = ceil((deadline - ProcessInfo.processInfo.systemUptime) * 1000)
                guard milliseconds > 0 else { throw PluginError.workerTimeout }
                let result = poll(&fd, 1, Int32(milliseconds))
                if result < 0 && errno == EINTR { continue }
                if result == 0 { throw PluginError.workerTimeout }
                guard result > 0, fd.revents & Int16(POLLIN) != 0 else { throw PluginError.worker }
                var byte: UInt8 = 0
                let count = read(fd.fd, &byte, 1)
                if count < 0 && errno == EINTR { continue }
                guard count == 1, byte == UInt8(ascii: "R") else { throw PluginError.worker }
                return
            }
        }.value
    }

    func stop() {
        try? control.fileHandleForWriting.close()
        guard process.isRunning else { return }
        // A responsive plugin exits on EOF. Bound teardown even if an approved worker hangs.
        for _ in 0..<20 {
            if !process.isRunning { return }
            usleep(5_000)
        }
        if process.isRunning { kill(process.processIdentifier, SIGKILL) }
        process.waitUntilExit()
    }

    deinit {
        stop()
        try? FileManager.default.removeItem(at: staging)
    }

    private static func profile(for scope: Scope) -> String {
        let restrictions: String
        let power: Bool
        switch scope {
        case .reviewed:
            restrictions = ""
            power = true
        case .author(let granted):
            restrictions = """
            (deny process-fork)
            (deny process-exec)
            (deny network*)
            (deny mach-lookup)
            """
            power = granted
        }
        let powerServices = """
        (allow mach-lookup (global-name "com.apple.iokit.powerdxpc")
                           (global-name "com.apple.PowerManagement.control")
                           (global-name "com.apple.system.notification_center"))
        """
        return """
        (version 1)
        (deny default)
        (import "system.sb")
        \(restrictions)
        (allow process-exec (literal (param "WORKER")))
        (allow file-read* (literal (param "WORKER")) (literal "/dev/null"))
        (allow file-map-executable (literal (param "WORKER")))
        (allow sysctl-read)
        \(power ? powerServices : "")
        """
    }
}
