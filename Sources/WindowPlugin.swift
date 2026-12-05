import Foundation
import CryptoKit
import Security
import zlib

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

// One stored ZIP member. Paths and file boundaries come exclusively from the signed inventory.
struct WindowArchive {
    let size: Int
    let archiveSize: UInt64
    let payloadEnd: UInt64
    let checksum: UInt32

    static func open(_ file: FileHandle) throws -> WindowArchive? {
        try file.seek(toOffset: 0)
        guard let header = try file.read(upToCount: 30), header.count == 30 else { throw PluginError.invalid }
        func number(_ data: Data, _ start: Int, _ count: Int) -> Int {
            data[start..<start+count].reversed().reduce(0) { ($0 << 8) | Int($1) }
        }
        // The existing one-page and switch profiles use a deflated plugin.json.
        guard number(header, 8, 2) == 0 else { return nil }
        let name = Data("window.bin".utf8)
        let size = number(header, 18, 4)
        guard number(header, 0, 4) == 0x04034b50, number(header, 6, 2) == 0,
              (5...514 * 1024 * 1024).contains(size), number(header, 22, 4) == size,
              number(header, 26, 2) == name.count, number(header, 28, 2) == 0,
              try file.read(upToCount: name.count) == name else { throw PluginError.invalid }
        let start = 30 + name.count
        let central = start + size
        let centralSize = 46 + name.count
        let end = try file.seekToEnd()
        guard end == UInt64(central + centralSize + 22) else { throw PluginError.invalid }
        try file.seek(toOffset: UInt64(central))
        guard let dir = try file.read(upToCount: centralSize), dir.count == centralSize,
              number(dir, 0, 4) == 0x02014b50, dir[8..<28] == header[6..<26],
              number(dir, 28, 2) == name.count, number(dir, 30, 4) == 0,
              number(dir, 34, 2) == 0, number(dir, 42, 4) == 0, dir.suffix(name.count) == name,
              let tail = try file.read(upToCount: 22), tail.count == 22, number(tail, 0, 4) == 0x06054b50,
              number(tail, 4, 4) == 0, number(tail, 8, 2) == 1, number(tail, 10, 2) == 1,
              number(tail, 12, 4) == centralSize, number(tail, 16, 4) == central,
              number(tail, 20, 2) == 0 else { throw PluginError.invalid }
        try file.seek(toOffset: UInt64(start))
        return WindowArchive(size: size, archiveSize: end, payloadEnd: UInt64(central), checksum: UInt32(number(header, 14, 4)))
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
        let archive: WindowArchive?
        if manifest.authorWindow {
            guard let container = try WindowArchive.open(input) else { throw PluginError.invalid }
            archive = container
        } else {
            guard try input.read(upToCount: Self.windowMagic.count) == Self.windowMagic else { throw PluginError.invalid }
            archive = nil
        }
        guard try Self.readReceipt(input) == bytes else { throw PluginError.invalid }
        var crc: UInt = 0
        func include(_ data: Data) {
            guard archive != nil else { return }
            crc = data.withUnsafeBytes { crc32(crc, $0.bindMemory(to: UInt8.self).baseAddress, UInt32(data.count)) }
        }
        var length = UInt32(bytes.count).bigEndian
        include(withUnsafeBytes(of: &length) { Data($0) })
        include(bytes)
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
                include(chunk)
                digest.update(data: chunk)
                try out.write(contentsOf: chunk)
                remaining -= chunk.count
            }
            guard Data(digest.finalize()).hexString == file.sha256 else { throw PluginError.invalid }
            if file.path == "MacOS/PluginApp" { try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: target.path) }
        }
        if let archive {
            guard crc == UInt(archive.checksum), try input.offset() == archive.payloadEnd else { throw PluginError.invalid }
        } else if !(try input.read(upToCount: 1) ?? Data()).isEmpty { throw PluginError.invalid }
        try verifyApplication(app)
        if manifest.authorWindow {
            // Preserve Gatekeeper provenance when installing a downloaded author package.
            let attribute = "com.apple.quarantine"
            let n = getxattr(source.path, attribute, nil, 0, 0, 0)
            if n > 0 {
                var value = [UInt8](repeating: 0, count: n)
                guard getxattr(source.path, attribute, &value, n, 0, 0) == n,
                      setxattr(app.path, attribute, value, n, 0, 0) == 0 else { throw PluginError.storage }
            } else if n < 0 && errno != ENOATTR && errno != ENOTSUP { throw PluginError.storage }
        }
    }

    func verifyApplication(_ app: URL) throws {
        // Pin the Mach-O (including its code signature), then validate all sealed resources against it.
        let executable = app.appendingPathComponent("Contents/MacOS/PluginApp")
        let digest = SHA256.hash(data: try Data(contentsOf: executable, options: .mappedIfSafe))
        guard Data(digest).hexString == manifest.files?.first(where: { $0.path == "MacOS/PluginApp" })?.sha256,
              let bundle = Bundle(url: app), bundle.bundleIdentifier == "local.niuma.plugin." + id,
              bundle.executableURL?.lastPathComponent == "PluginApp" else { throw PluginError.invalid }
        if manifest.authorWindow {
            let plist = try Data(contentsOf: app.appendingPathComponent("Contents/Info.plist"))
            guard Data(SHA256.hash(data: plist)).hexString == manifest.files?.first(where: { $0.path == "Info.plist" })?.sha256,
                  let info = try PropertyListSerialization.propertyList(from: plist, format: nil) as? [String: Any]
            else { throw PluginError.invalid }
            if manifest.managedWindow != nil || info["NiMaManagedWindow"] != nil {
                func boolean(_ key: String, _ expected: Bool) -> Bool {
                    guard let value = info[key] as? NSNumber else { return false }
                    return CFGetTypeID(value) == CFBooleanGetTypeID() && value.boolValue == expected
                }
                guard manifest.managedWindow == "1", info["NiMaManagedWindow"] as? String == "1",
                      boolean("LSUIElement", true), info["LSBackgroundOnly"] == nil || boolean("LSBackgroundOnly", false)
                else { throw PluginError.invalid }
            }
        }
        var code: SecStaticCode?
        guard SecStaticCodeCreateWithPath(app as CFURL, [], &code) == errSecSuccess, let code,
              SecStaticCodeCheckValidity(code, SecCSFlags(rawValue: kSecCSStrictValidate), nil) == errSecSuccess
        else { throw PluginError.invalid }
    }
}

private extension Data {
    var hexString: String { map { String(format: "%02x", $0) }.joined() }
}
