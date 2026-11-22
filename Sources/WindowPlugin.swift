import Foundation
import CryptoKit
import Security

struct PluginFile: Codable {
    let path: String
    let size: Int
    let sha256: String

    static func validInventory(_ files: [PluginFile]) -> Bool {
        guard (1...256).contains(files.count) else { return false }
        var paths: Set<String> = []
        var total = 0
        let safe = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-_.")
        for entry in files {
            let parts = entry.path.components(separatedBy: "/")
            guard entry.path.utf8.count <= 240, parts.allSatisfy({ !$0.isEmpty && !$0.hasPrefix(".") &&
                      $0.unicodeScalars.allSatisfy(safe.contains) }),
                  paths.insert(entry.path.lowercased()).inserted, (0...256*1024*1024).contains(entry.size),
                  entry.sha256.utf8.count == 64,
                  entry.sha256.utf8.allSatisfy({ (48...57).contains($0) || (97...102).contains($0) })
            else { return false }
            total += entry.size
        }
        return total <= 512*1024*1024 && paths.isSuperset(of: ["macos/pluginapp","info.plist","_codesignature/coderesources"])
    }
}

extension PluginPackage {
    static let windowMagic = Data("HHPLUG3\n".utf8)

    static func readReceipt(_ stream: FileHandle) throws -> Data {
        guard let length = try stream.read(upToCount: 4), length.count == 4 else { throw PluginError.invalid }
        let count = length.reduce(0) { ($0 << 8) | Int($1) }
        guard (1...sizeLimit).contains(count), let bytes = try stream.read(upToCount: count),
              bytes.count == count else { throw PluginError.invalid }
        return bytes
    }

    func stageApplication(beside destination: URL) throws -> URL {
        let fm = FileManager.default
        let directory = destination.deletingLastPathComponent()
        try fm.createDirectory(at: directory, withIntermediateDirectories: true)
        let stage = directory.appendingPathComponent(UUID().uuidString + ".app")
        do {
            try extractApplication(to: stage)
            return stage
        } catch {
            try? fm.removeItem(at: stage)
            throw error
        }
    }

    func extractApplication(to app: URL) throws {
        guard let source = payloadURL, let inventory = manifest.files else { throw PluginError.invalid }
        let input = try FileHandle(forReadingFrom: source)
        defer { try? input.close() }
        guard try input.read(upToCount: Self.windowMagic.count) == Self.windowMagic,
              try Self.readReceipt(input) == bytes else { throw PluginError.invalid }
        let contents = app.appendingPathComponent("Contents")
        for file in inventory {
            let target = contents.appendingPathComponent(file.path)
            try FileManager.default.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
            guard !FileManager.default.fileExists(atPath: target.path),
                  FileManager.default.createFile(atPath: target.path, contents: nil) else { throw PluginError.invalid }
            let out = try FileHandle(forWritingTo: target)
            defer { try? out.close() }
            var remaining = file.size
            var digest = SHA256()
            while remaining > 0 {
                guard let chunk = try input.read(upToCount: min(1 << 20, remaining)), !chunk.isEmpty else { throw PluginError.invalid }
                digest.update(data: chunk)
                try out.write(contentsOf: chunk)
                remaining -= chunk.count
            }
            guard Data(digest.finalize()).hexString == file.sha256 else { throw PluginError.invalid }
            if file.path == "MacOS/PluginApp" { try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: target.path) }
        }
        guard (try input.read(upToCount: 1) ?? Data()).isEmpty else { throw PluginError.invalid }
        try verifyApplication(app)
    }

    func verifyApplication(_ app: URL) throws {
        // Pin the Mach-O (including its code signature), then validate all sealed resources against it.
        let executable = app.appendingPathComponent("Contents/MacOS/PluginApp")
        let digest = SHA256.hash(data: try Data(contentsOf: executable, options: .mappedIfSafe))
        guard Data(digest).hexString == manifest.files?.first(where: { $0.path == "MacOS/PluginApp" })?.sha256,
              let bundle = Bundle(url: app), bundle.bundleIdentifier == "local.niuma.plugin." + id,
              bundle.executableURL?.lastPathComponent == "PluginApp" else { throw PluginError.invalid }
        var code: SecStaticCode?
        guard SecStaticCodeCreateWithPath(app as CFURL, [], &code) == errSecSuccess, let code,
              SecStaticCodeCheckValidity(code, SecCSFlags(rawValue: kSecCSStrictValidate), nil) == errSecSuccess
        else { throw PluginError.invalid }
    }
}

private extension Data {
    var hexString: String { map { String(format: "%02x", $0) }.joined() }
}
