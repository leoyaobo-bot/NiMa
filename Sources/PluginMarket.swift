import Foundation
import CryptoKit

enum MarketAction {
    case install, update, installed, incompatible
}

struct MarketEntry: Codable, Identifiable {
    let id: String
    let name: [String: String]
    let summary: [String: String]
    let build: Int
    let minimumHostBuild: Int
    let filename: String
    let size: Int64
    let sha256: String
    let receiptSHA256: String

    func localized(_ field: [String: String]) -> String {
        let language = Bundle.preferredLocalizations(from: ["en", "zh-Hans"]).first ?? "zh-Hans"
        return field[language] ?? field["zh-Hans"] ?? id
    }

    func state(installed: Int?, host: Int) -> MarketAction {
        if let installed, installed >= build { return .installed }
        if host < minimumHostBuild { return .incompatible }
        return installed == nil ? .install : .update
    }

    func package(in directory: URL, publisher: Data) throws -> PluginPackage {
        let root = directory.resolvingSymlinksInPath().standardizedFileURL
        let file = root.appendingPathComponent(filename).resolvingSymlinksInPath().standardizedFileURL
        guard file.deletingLastPathComponent().path == root.path else { throw MarketError.package }
        let values = try file.resourceValues(forKeys: [.fileSizeKey, .isRegularFileKey])
        guard values.isRegularFile == true, let bytes = values.fileSize, Int64(bytes) == size else { throw MarketError.package }
        let package = try PluginPackage.read(file)
        guard package.id == id, package.manifest.build == build, package.publisher == publisher,
              Self.hex(SHA256.hash(data: package.bytes)) == receiptSHA256 else { throw MarketError.package }
        let input = try FileHandle(forReadingFrom: file)
        defer { try? input.close() }
        var digest = SHA256()
        var read: Int64 = 0
        while let data = try input.read(upToCount: 1 << 20), !data.isEmpty {
            try Task.checkCancellation()
            read += Int64(data.count)
            guard read <= size else { throw MarketError.package }
            digest.update(data: data)
        }
        guard read == size, Self.hex(digest.finalize()) == sha256 else { throw MarketError.package }
        return package
    }

    private static func hex(_ digest: SHA256.Digest) -> String {
        digest.map { String(format: "%02x", $0) }.joined()
    }
}

enum MarketError: LocalizedError {
    case catalog, package, incompatible, missing
    var errorDescription: String? {
        switch self {
        case .catalog: return L10n.text("插件市场目录的签名或内容无效。")
        case .package: return L10n.text("插件包与市场记录不一致，请重新获取完整的市场文件。")
        case .incompatible: return L10n.text("请先更新快乐马，再安装此插件。")
        case .missing: return L10n.text("请选择包含 catalog.json 的本地市场目录。")
        }
    }
}

struct PluginMarket: Codable {
    let schema: Int
    let entries: [MarketEntry]

    static var hostBuild: Int {
        Int(Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "") ?? 0
    }

    static func load(directory: URL, key: Data) throws -> Self {
        let file = directory.appendingPathComponent("catalog.json")
        guard FileManager.default.fileExists(atPath: file.path) else { throw MarketError.missing }
        let handle = try FileHandle(forReadingFrom: file)
        defer { try? handle.close() }
        let data = try handle.read(upToCount: 256 * 1024 + 1) ?? Data()
        struct Signed: Decodable { let catalog: Data; let signature: Data }
        guard data.count <= 256 * 1024,
              let signed = try? JSONDecoder().decode(Signed.self, from: data),
              let publisher = try? Curve25519.Signing.PublicKey(rawRepresentation: key),
              publisher.isValidSignature(signed.signature, for: signed.catalog),
              let market = try? JSONDecoder().decode(Self.self, from: signed.catalog),
              market.schema == 1, market.entries.count <= 128 else { throw MarketError.catalog }
        var seen = Set<String>()
        let chars = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-_.")
        for entry in market.entries {
            guard UUID(uuidString: entry.id)?.uuidString.lowercased() == entry.id, seen.insert(entry.id).inserted,
                  entry.build > 0, entry.minimumHostBuild > 0, (1...600_000_000).contains(entry.size),
                  entry.filename.hasSuffix(".hhplugin"), !entry.filename.hasPrefix("."), entry.filename.count <= 180,
                  entry.filename.unicodeScalars.allSatisfy(chars.contains),
                  [entry.sha256, entry.receiptSHA256].allSatisfy({ $0.utf8.count == 64 && $0.utf8.allSatisfy { (48...57).contains($0) || (97...102).contains($0) } }),
                  [entry.name, entry.summary].allSatisfy({ Set($0.keys) == ["en","zh-Hans"] && $0.values.allSatisfy { !$0.isEmpty && $0.count <= 240 } })
            else { throw MarketError.catalog }
        }
        return market
    }
}
