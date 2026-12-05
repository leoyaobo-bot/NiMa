import Foundation
import ImageIO
import CryptoKit
import Darwin
import Observation

struct PluginManifest: Codable {
    static let keepAwakeID = "640daf11-8a8c-41c5-948b-31e290a1ad01"
    static let pdfID = "d12893f2-46ff-496d-ad33-2eb10869c44b"
    let format: Int
    var id: String
    var build: Int
    let name: [String: String]
    var authorName: String? = nil
    var summary: [String: String]? = nil
    let action: String
    var permissions: [String]? = nil
    var program: Data? = nil
    var review: Data? = nil
    var files: [PluginFile]? = nil
    var html: String? = nil
    var iconPNG: Data? = nil
    var managedWindow: String? = nil
    var isPHK: Bool { (4...6).contains(format) }
    var opensWindow: Bool { isWindow || format == 4 }
    var isWindow: Bool { format == 3 || format == 6 }
    var authorWindow: Bool { format == 6 }

    private func localized(_ values: [String: String]) -> String? {
        let preferred = Bundle.preferredLocalizations(from: ["en", "zh-Hans"]).first ?? "zh-Hans"
        return values[preferred] ?? values["zh-Hans"]
    }

    var displayName: String { localized(name) ?? id }

    var displaySummary: String {
        if let summary, let text = localized(summary) { return text }
        // Older signed packages predate author-supplied descriptions.
        if id == Self.pdfID { return L10n.text("可将 Word、PowerPoint 文件和图片转成 PDF，断网也能用。") }
        if isWindow { return L10n.text("在本机读取所选文件并导出结果。") }
        return L10n.text("打开开关后，Mac 即使闲置也会保持唤醒，屏幕会保持点亮。")
    }

    func validateSummary() throws {
        guard let summary, Set(summary.keys) == ["zh-Hans", "en"],
              summary.values.allSatisfy({ !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty &&
                  $0.count <= 240 && $0.rangeOfCharacter(from: .controlCharacters) == nil })
        else { throw PluginError.summary }
    }

}

struct PluginPackage {
    struct Envelope: Codable {
        let manifest: Data
        let publicKey: Data
        let signature: Data
    }

    static let sizeLimit = 1024 * 1024
    let manifest: PluginManifest
    let iconImage: CGImage?
    let publisher: Data
    let bytes: Data
    var payloadURL: URL? = nil
    var compressedSize: Int64? = nil
    var marketVersion: String? = nil
    var id: String { manifest.id.lowercased() }

    var packageSize: Int64 {
        if let compressedSize { return compressedSize }
        guard let files = manifest.files else { return Int64(bytes.count) }
        // Window packages contain the magic, a four-byte receipt length, the receipt and raw files.
        return files.reduce(Int64(Self.windowMagic.count + 4 + bytes.count)) { $0 + Int64($1.size) }
    }

    func authorName(officialKey: Data) -> String {
        if publisher == officialKey { return L10n.text("快乐马官方") }
        return manifest.authorName ?? L10n.text("未署名作者")
    }

    static func readDropped(_ urls: [URL]) throws -> PluginPackage {
        guard urls.count == 1, let url = urls.first, url.isFileURL,
              url.pathExtension.lowercased() == "phk",
              try url.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile == true
        else { throw PluginError.dropFile }
        let package = try read(url)
        guard package.manifest.isPHK else { throw PluginError.invalid }
        return package
    }

    static func read(_ url: URL) throws -> PluginPackage {
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        let header = try handle.read(upToCount: windowMagic.count)
        if header?.starts(with: [0x50,0x4b,0x03,0x04]) == true {
            try handle.seek(toOffset: 0)
            if let container = try WindowArchive.open(handle) {
                let receipt = try readReceipt(handle)
                var package = try decode(receipt)
                guard package.manifest.authorWindow, let files = package.manifest.files,
                      files.reduce(4 + receipt.count, { $0 + $1.size }) == container.size else { throw PluginError.invalid }
                package.payloadURL = url
                package.compressedSize = Int64(container.archiveSize)
                return package
            }
            try handle.seek(toOffset: 0)
            let limit = sizeLimit + 4096
            let archive = try handle.read(upToCount: limit + 1) ?? Data()
            guard archive.count <= limit else { throw PluginError.invalid }
            var package = try decode(PHKArchive.envelope(archive))
            package.compressedSize = Int64(archive.count)
            guard package.manifest.isPHK, !package.manifest.isWindow else { throw PluginError.invalid }
            return package
        }
        if header == windowMagic {
            var package = try decode(readReceipt(handle))
            guard package.manifest.format == 3 else { throw PluginError.invalid }
            package.payloadURL = url
            return package
        }
        try handle.seek(toOffset: 0)
        let package = try decode(handle.read(upToCount: sizeLimit + 1) ?? Data())
        guard !package.manifest.opensWindow, !package.manifest.isPHK else { throw PluginError.invalid }
        return package
    }

    static func decode(_ bytes: Data) throws -> PluginPackage {
        guard bytes.count <= sizeLimit else { throw PluginError.invalid }
        let decoder = JSONDecoder()
        guard let envelope = try? decoder.decode(Envelope.self, from: bytes),
              let key = try? Curve25519.Signing.PublicKey(rawRepresentation: envelope.publicKey),
              key.isValidSignature(envelope.signature, for: envelope.manifest)
        else { throw PluginError.invalid }
        let manifest = try parseManifest(envelope.manifest)
        let iconImage = try manifest.iconPNG.map(decodeIcon)
        return PluginPackage(manifest: manifest, iconImage: iconImage, publisher: envelope.publicKey, bytes: bytes)
    }

    private static func decodeIcon(_ data: Data) throws -> CGImage {
        guard data.count <= 128 * 1024, data.starts(with: [137,80,78,71,13,10,26,10]),
              let source = CGImageSourceCreateWithData(data as CFData, nil),
              CGImageSourceGetCount(source) == 1,
              let meta = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let width = meta[kCGImagePropertyPixelWidth] as? Int, (1...512).contains(width),
              meta[kCGImagePropertyPixelHeight] as? Int == width,
              let image = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceThumbnailMaxPixelSize: 96,
                kCGImageSourceShouldCacheImmediately: true
              ] as CFDictionary), CGImageSourceGetStatusAtIndex(source, 0) == .statusComplete
        else { throw PluginError.invalid }
        return image
    }

    static func parseManifest(_ data: Data) throws -> PluginManifest {
        guard data.count <= sizeLimit,
              let fields = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
        else { throw PluginError.invalid }
        // decode(_:) verifies the author signature before we trust a package target.
        let declaredPlatform = fields["platform"] as? String
        if fields["platform"] != nil {
            guard let declaredPlatform, !declaredPlatform.isEmpty else { throw PluginError.invalid }
            guard MarketClient.current.supports(platform: declaredPlatform) else { throw MarketError.platform }
        }
        guard let manifest = try? JSONDecoder().decode(PluginManifest.self, from: data),
              UUID(uuidString: manifest.id) != nil, manifest.build > 0,
              Set(manifest.name.keys) == ["zh-Hans", "en"],
              manifest.name.values.allSatisfy({ !$0.trimmingCharacters(in: .whitespaces).isEmpty &&
                  $0.count <= 50 && $0.rangeOfCharacter(from: .controlCharacters) == nil })
        else { throw PluginError.invalid }
        if (1...6).contains(manifest.format) {
            let runtimePlatform = manifest.format == 4 ? "web" : "macos"
            guard MarketClient.current.supports(platform: runtimePlatform) else { throw MarketError.platform }
            guard declaredPlatform == nil || (manifest.isPHK && declaredPlatform == runtimePlatform) else {
                throw PluginError.invalid
            }
        }
        var base: Set<String> = ["format", "id", "build", "name", "action"]
        if fields.keys.contains("authorName") {
            guard let author = manifest.authorName, !author.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                  author.count <= 50, author.rangeOfCharacter(from: .controlCharacters) == nil else { throw PluginError.invalid }
            base.insert("authorName")
        }
        if fields.keys.contains("summary") {
            try manifest.validateSummary()
            base.insert("summary")
        }
        var keys = Set(fields.keys)
        if keys.remove("managedWindow") != nil {
            guard manifest.authorWindow, manifest.managedWindow == "1" else { throw PluginError.invalid }
        }
        if manifest.isPHK { keys.remove("platform") }
        if keys.remove("iconPNG") != nil {
            guard manifest.isPHK, manifest.iconPNG != nil else { throw PluginError.invalid }
        }
        switch manifest.format {
        case 1:
            guard Set(fields.keys) == base, manifest.action == "power.preventIdleSleep" else { throw PluginError.invalid }
        case 2:
            let keys = base.union(["permissions", "program"])
            guard Set(fields.keys) == (manifest.review == nil ? keys : keys.union(["review"])),
                  manifest.action == "process.toggle", manifest.permissions == ["power.assertions"],
                  let code = manifest.program, code.starts(with: [0xcf, 0xfa, 0xed, 0xfe])
            else { throw PluginError.invalid }
        case 3:
            guard Set(fields.keys) == base.union(["permissions","files"]), manifest.action == "application.window",
                  manifest.permissions == ["files.userSelected"], let files = manifest.files,
                  PluginFile.validInventory(files) else { throw PluginError.invalid }
        case 6:
            guard keys == ["format","id","build","name","authorName","summary","action","permissions","files"],
                  manifest.authorName != nil, manifest.summary != nil, manifest.action == "native.window",
                  manifest.permissions == ["native.application"], let files = manifest.files,
                  PluginFile.validInventory(files) else { throw PluginError.invalid }
        case 4:
            guard keys == ["format","id","build","name","authorName","summary","action","permissions","html"],
                  manifest.action == "web.offline", manifest.permissions == [],
                  let page = manifest.html, !page.isEmpty, page.utf8.count <= 512 * 1024,
                  manifest.authorName!.count <= 32, manifest.name.values.allSatisfy({ $0.count <= 24 }),
                  manifest.summary!.values.allSatisfy({ $0.count <= 120 }) else { throw PluginError.invalid }
        case 5:
            guard keys == ["format","id","build","name","summary","authorName","action","permissions","program"],
                  manifest.action == "native.toggle", let author = manifest.authorName, author.count <= 32,
                  let summary = manifest.summary, summary.values.allSatisfy({ $0.count <= 120 }),
                  manifest.name.values.allSatisfy({ $0.count <= 24 }),
                  manifest.permissions == [] || manifest.permissions == ["power.assertions"],
                  let code = manifest.program, code.count >= 32, code.count <= 512 * 1024,
                  code.starts(with: [0xcf,0xfa,0xed,0xfe, 0x0c,0,0,1]),
                  Array(code[12..<16]) == [2,0,0,0] else { throw PluginError.invalid }
        default: throw PluginError.invalid
        }
        return manifest
    }

    static func sign(_ manifest: PluginManifest, with key: Curve25519.Signing.PrivateKey) throws -> Data {
        try manifest.validateSummary()
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        let payload = try encoder.encode(manifest)
        return try encoder.encode(Envelope(manifest: payload, publicKey: key.publicKey.rawRepresentation,
                                           signature: key.signature(for: payload)))
    }
}

enum PluginAccess: String {
    case native = "native.application"
    case files = "files.userSelected"
    case power = "power.assertions"
}

struct InstalledPlugin: Identifiable {
    let package: PluginPackage
    var enabled: Bool
    // An absent decision can be granted by the first deliberate menu toggle.
    var powerDecision: Bool? = nil
    var powerAllowed: Bool { powerDecision == true }
    var filesAllowed = false
    var id: String { package.id }

    var requestedAccess: [PluginAccess] {
        let manifest = package.manifest
        if manifest.format == 1 && manifest.action == "power.preventIdleSleep" { return [.power] }
        return (manifest.permissions ?? []).compactMap(PluginAccess.init(rawValue:))
    }

    func allows(_ access: PluginAccess) -> Bool {
        switch access {
        case .native, .files: return filesAllowed
        case .power: return powerAllowed
        }
    }
}

enum PluginError: LocalizedError {
    case launchTimeout, launchFailed, workerTimeout
    case dropFile, summary, invalid, publisher, version, storage, active, changed, permission, unreviewed, worker, windowOpen, fileAccess
    var errorDescription: String? {
        let key: String
        switch self {
        case .launchTimeout: key = "等待应用窗口超时，点按应用可重试。"
        case .launchFailed: key = "应用启动失败，点按应用可重试。"
        case .dropFile: key = "请一次拖入一个 .phk 安装包。"
        case .summary: return L10n.text("请填写中英文工具描述，每项最多 240 个字符。")
        case .windowOpen: key = "请先关闭插件窗口，完成当前任务后重试。"
        case .fileAccess: key = "请先允许插件处理所选文件。"
        case .workerTimeout: key = "插件启动超时，请稍后重试。"
        case .worker: key = "插件未能在受限环境中启动。"
        case .permission: key = "请在「设置 → 应用管理 → 已安装 → 查看授权」中开启「控制空闲休眠」。"
        case .unreviewed: key = "此原生插件尚未获得受信任发布者签名。"
        case .invalid: key = "插件格式、签名或声明的功能无效。"
        case .publisher: key = "发布身份不匹配，无法替换此插件。"
        case .version: key = "已安装相同或更高版本。"
        case .storage: key = "插件记录无法读取，请检查本机插件目录。"
        case .changed: key = "插件列表已更新，请重试。"
        case .active: key = "请先关闭正在使用的插件开关，再更新。"
        }
        return L10n.text(key)
    }
}

@Observable
final class PluginStore {
    private struct Record: Codable {
        let bytes: Data
        let enabled: Bool
        let powerAllowed: Bool?
        let filesAllowed: Bool?
        var compressedSize: Int64? = nil
        var marketVersion: String? = nil
    }
    private let file: URL
    let officialKey: Data
    private var unreadable: [Record] = []
    private var savedBytes: Data?
    var hasUnreadableItems: Bool { !unreadable.isEmpty }
    private(set) var items: [InstalledPlugin] = []
    private(set) var loadFailed = false

    init(directory: URL, officialKey: Data) {
        self.file = directory.appendingPathComponent("installed-v2.json")
        self.officialKey = officialKey
        reload()
    }

    private func reload() {
        items = []
        savedBytes = nil
        unreadable = []
        loadFailed = false
        do {
            let bytes: Data
            do {
                bytes = try Data(contentsOf: file)
                savedBytes = bytes
            } catch let error as CocoaError where error.code == .fileReadNoSuchFile {
                // Read old installs once; subsequent writes belong to the new host. Build 5 can still roll back.
                bytes = try Data(contentsOf: file.deletingLastPathComponent().appendingPathComponent("installed-v1.json"))
            }
            let records = try JSONDecoder().decode([Record].self, from: bytes)
            var seen: Set<String> = []
            for record in records {
                do {
                    var package = try PluginPackage.decode(record.bytes)
                    if package.manifest.isPHK { package.compressedSize = record.compressedSize }
                    package.marketVersion = record.marketVersion
                    try verifyPublisher(package)
                    guard seen.insert(package.id).inserted else { throw PluginError.storage }
                    items.append(InstalledPlugin(package: package, enabled: record.enabled, powerDecision: record.powerAllowed, filesAllowed: record.filesAllowed ?? false))
                } catch {
                    unreadable.append(record)
                }
            }
        } catch let error as CocoaError where error.code == .fileReadNoSuchFile {
            // A fresh installation starts with an empty menu.
        } catch {
            loadFailed = true
        }
    }

    private func verifyPublisher(_ package: PluginPackage) throws {
        if package.manifest.format == 3 && package.publisher != officialKey { throw PluginError.unreviewed }
        if [PluginManifest.keepAwakeID, PluginManifest.pdfID].contains(package.id) && package.publisher != officialKey {
            throw PluginError.publisher
        }
        // Only the format 5 isolated switch runner accepts author-built code.
        if package.manifest.format != 5, let program = package.manifest.program, package.publisher != officialKey {
            guard let receipt = package.manifest.review,
                  let approved = try? PluginPackage.decode(receipt), approved.publisher == officialKey,
                  approved.manifest.program == program,
                  approved.manifest.permissions == package.manifest.permissions else { throw PluginError.unreviewed }
        }
    }

    func validateInstall(_ package: PluginPackage) throws {
        guard !loadFailed else { throw PluginError.storage }
        try verifyPublisher(package)
        if let old = items.first(where: { $0.id == package.id }) {
            guard package.publisher == old.package.publisher else { throw PluginError.publisher }
            if old.package.manifest.managedWindow != nil && package.manifest.managedWindow == nil {
                throw PluginError.invalid
            }
            guard package.manifest.build > old.package.manifest.build else { throw PluginError.version }
        }
    }

    func applicationURL(_ package: PluginPackage) -> URL {
        file.deletingLastPathComponent().appendingPathComponent("Applications")
            .appendingPathComponent(package.id + "-" + String(package.manifest.build) + ".app")
    }

    func verifiedApplication(for package: PluginPackage) throws -> URL {
        try verifyPublisher(package)
        guard package.manifest.isWindow else { throw PluginError.unreviewed }
        let app = applicationURL(package)
        try package.verifyApplication(app)
        return app
    }

    func install(_ package: PluginPackage, stagedApplication: URL? = nil) throws {
        try validateInstall(package)
        var next = items
        if let i = next.firstIndex(where: { $0.id == package.id }) {
            next[i] = InstalledPlugin(package: package, enabled: next[i].enabled, powerDecision: next[i].requestedAccess.contains(.power) ? next[i].powerDecision : nil, filesAllowed: next[i].package.manifest.format == package.manifest.format && next[i].filesAllowed)
        } else {
            next.append(InstalledPlugin(package: package, enabled: true))
        }
        guard package.manifest.isWindow else { try save(next); return }
        let destination = applicationURL(package)
        let fm = FileManager.default
        let stage = try stagedApplication ?? package.stageApplication(beside: destination)
        defer { try? fm.removeItem(at: stage) }
        try save(next, rollback: { try? fm.removeItem(at: destination) }) {
            // A prior interrupted installation can leave an unpublished directory at this version.
            if fm.fileExists(atPath: destination.path) { try fm.removeItem(at: destination) }
            try fm.moveItem(at: stage, to: destination)
        }
    }

    func setEnabled(_ id: String, _ enabled: Bool) throws {
        var next = items
        guard let index = next.firstIndex(where: { $0.id == id }) else { throw PluginError.storage }
        next[index].enabled = enabled
        try save(next)
    }

    func setPowerAllowed(_ id: String, _ allowed: Bool) throws {
        var next = items
        guard let i = next.firstIndex(where: { $0.id == id }) else { throw PluginError.storage }
        next[i].powerDecision = allowed
        try save(next)
    }

    func setFileAccess(_ id: String, _ allowed: Bool) throws {
        var next = items
        guard let i = next.firstIndex(where: { $0.id == id && $0.package.manifest.isWindow }) else { throw PluginError.storage }
        next[i].filesAllowed = allowed
        try save(next)
    }

    // Stable across builds; another signing key cannot inherit retained settings.
    func managedRoot(_ package: PluginPackage) -> URL {
        let key = SHA256.hash(data: package.publisher).map { String(format: "%02x", $0) }.joined()
        return file.deletingLastPathComponent().appendingPathComponent("Managed")
            .appendingPathComponent(package.id + "-" + key)
    }

    private static let folders = ["Data", "Cache", "Components", "Temp"]

    private func checkedDirectory(_ url: URL, create: Bool) throws {
        var info = stat()
        if lstat(url.path, &info) != 0 {
            guard errno == ENOENT else { throw PluginError.storage }
            if create { guard mkdir(url.path, 0o700) == 0 else { throw PluginError.storage } }
        } else if info.st_mode & S_IFMT != S_IFDIR {
            throw PluginError.storage
        }
    }

    func managedEnvironment(_ package: PluginPackage, create: Bool = true) throws -> [String: String] {
        guard package.manifest.managedWindow != nil else { return [:] }
        let root = managedRoot(package)
        for url in [file.deletingLastPathComponent(), root.deletingLastPathComponent(), root] {
            try checkedDirectory(url, create: create)
        }
        var result = [String: String]()
        for name in Self.folders {
            let url = root.appendingPathComponent(name)
            try checkedDirectory(url, create: create)
            result["NIMA_" + name.uppercased() + "_DIR"] = url.path
        }
        result["TMPDIR"] = root.appendingPathComponent("Temp").path + "/"
        return result
    }

    func remove(_ id: String, keepData: Bool = false) throws {
        let next = items.filter { $0.id != id }
        guard let package = items.first(where: { $0.id == id })?.package,
              package.manifest.managedWindow != nil else { try save(next); return }
        let fm = FileManager.default
        let root = managedRoot(package)
        let app = applicationURL(package)
        var moved = [(URL, URL)]()
        func restore() {
            for (original, staged) in moved.reversed() { try? fm.moveItem(at: staged, to: original) }
        }
        try save(next, rollback: restore) {
            _ = try managedEnvironment(package, create: false)
            try checkedDirectory(app.deletingLastPathComponent(), create: false)
            try checkedDirectory(app, create: false)
            // Never traverse an engine volume left mounted after a crash.
            var mounts: UnsafeMutablePointer<statfs>?
            let count = getmntinfo(&mounts, MNT_NOWAIT)
            guard count > 0, let mounts else { throw PluginError.storage }
            for i in 0..<Int(count) {
                let path = withUnsafeBytes(of: mounts[i].f_mntonname) { String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self) }
                let point = URL(fileURLWithPath: path).resolvingSymlinksInPath().path + "/"
                if [root, app].contains(where: { point.hasPrefix($0.resolvingSymlinksInPath().path + "/") }) {
                    throw PluginError.windowOpen
                }
            }
            let targets = keepData ? Self.folders.filter { $0 != "Data" }.map { root.appendingPathComponent($0) } : [root]
            do {
                for url in [app] + targets where fm.fileExists(atPath: url.path) {
                    let staged = file.deletingLastPathComponent().appendingPathComponent(".remove-" + UUID().uuidString)
                    try fm.moveItem(at: url, to: staged)
                    moved.append((url, staged))
                }
            } catch { restore(); throw error }
        }
        for (_, staged) in moved { try fm.removeItem(at: staged) }
    }

    private func save(_ next: [InstalledPlugin], rollback: () -> Void = {}, prepare: () throws -> Void = {}) throws {
        guard !loadFailed else { throw PluginError.storage }
        let records = next.map { Record(bytes: $0.package.bytes, enabled: $0.enabled, powerAllowed: $0.powerDecision, filesAllowed: $0.filesAllowed, compressedSize: $0.package.compressedSize, marketVersion: $0.package.marketVersion) } + unreadable
        let data = try JSONEncoder().encode(records)
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        let lock = open(file.appendingPathExtension("lock").path, O_CREAT | O_RDWR | O_CLOEXEC, 0o600)
        guard lock >= 0 else { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
        defer { close(lock) }
        guard flock(lock, LOCK_EX | LOCK_NB) == 0 else { throw PluginError.changed }
        defer { flock(lock, LOCK_UN) }
        let existing: Data?
        do { existing = try Data(contentsOf: file) }
        catch let error as CocoaError where error.code == .fileReadNoSuchFile { existing = nil }
        guard existing == savedBytes else {
            reload()
            throw PluginError.changed
        }
        try prepare()
        do { try data.write(to: file, options: .atomic) }
        catch { rollback(); throw error }
        for old in items where old.package.manifest.isWindow && !next.contains(where: {
            $0.id == old.id && $0.package.manifest.build == old.package.manifest.build
        }) {
            try? FileManager.default.removeItem(at: applicationURL(old.package))
        }
        savedBytes = data
        items = next
    }
}
