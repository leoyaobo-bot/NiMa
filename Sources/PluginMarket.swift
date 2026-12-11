import Foundation
import CryptoKit

enum RepositorySource: String, CaseIterable {
    case github, domestic

    static let preferenceKey = "verifiedRepositorySource"
    static var preferred: Self {
        Self(rawValue: UserDefaults.standard.string(forKey: preferenceKey) ?? "") ?? .github
    }

    func remember() { UserDefaults.standard.set(rawValue, forKey: Self.preferenceKey) }

    var title: String { L10n.text(self == .domestic ? "国内镜像" : "其他镜像") }

    private func raw(_ repository: String, _ directory: String) -> URL {
        let root = self == .domestic
            ? "https://cnb.cool/MR.Y/\(repository)/-/git/raw/main/"
            : "https://raw.githubusercontent.com/leoyaobo-bot/\(repository)/main/"
        return URL(string: root + directory + "/")!
    }

    var store: URL { raw("NiMaStore", "apps") }
    var channels: URL { raw("NiMa", "channels") }

    // The caller verifies the signed GitHub URL before mapping the same release tag.
    func releaseDirectory(for url: URL) -> URL {
        let directory = url.deletingLastPathComponent()
        if self == .github { return directory }
        return URL(string: "https://cnb.cool/MR.Y/NiMa/-/releases/download/")!
            .appendingPathComponent(directory.lastPathComponent)
    }

    // Retry the read, including verification, but never repeat an installation.
    func read<T>(_ operation: (Self) async throws -> T) async throws -> (Self, T) {
        try Task.checkCancellation()
        do { return (self, try await operation(self)) }
        catch {
            try Task.checkCancellation()
            if error is CancellationError { throw error }
            let alternate: Self = self == .domestic ? .github : .domestic
            return (alternate, try await operation(alternate))
        }
    }
}

enum MarketAction {
    case install, update, installed, incompatible
}

struct MarketClient {
    let os: String
    let supportsWeb: Bool

    static let macOS = MarketClient(os: "macos", supportsWeb: true)
    #if os(macOS)
    static let current = macOS
    #elseif os(Windows)
    static let current = MarketClient(os: "windows", supportsWeb: false)
    #else
    static let current = MarketClient(os: "unsupported", supportsWeb: false)
    #endif

    func supports(_ entry: MarketEntry) -> Bool {
        // Before platform metadata, author-signed listings without an action were offline pages.
        let legacyWeb = entry.authorKey != nil && entry.action == nil
        let target = entry.platform ?? (legacyWeb ? "web" : "macos")
        return supports(platform: target) && (target != "web" || legacyWeb)
    }

    func supports(platform target: String) -> Bool {
        if target == "web" { return supportsWeb }
        return (target == "macos" || target == "windows") && target == os
    }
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
    var authorKey: Data? = nil
    var authorName: String? = nil

    var version: String? = nil
    var category: String? = nil
    var action: String? = nil   // Older signed catalog entries describe offline pages.

    var platform: String? = nil

    func iconURL(source: RepositorySource) -> URL {
        source.store.appending(path: id).appending(path: "icon.png").appending(queryItems: [URLQueryItem(name: "build", value: String(build))])
    }

    var displayVersion: String {
        if let version, !version.isEmpty { return version }
        return String(build)
    }

    func matches(_ query: String) -> Bool {
        let words = query.split(whereSeparator: { $0.isWhitespace })
        let fields = Array(name.values) + Array(summary.values) + [authorName ?? L10n.text("快乐马官方")]
        return words.allSatisfy { word in
            fields.contains { $0.range(of: String(word), options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive]) != nil }
        }
    }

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
        return try verifiedPackage(at: file, publisher: publisher)
    }

    func verifiedPackage(at file: URL, publisher: Data) throws -> PluginPackage {
        let values = try file.resourceValues(forKeys: [.fileSizeKey, .isRegularFileKey])
        guard values.isRegularFile == true, let bytes = values.fileSize, Int64(bytes) == size else { throw MarketError.package }
        var package = try PluginPackage.read(file)
        guard package.id == id, package.manifest.build == build, package.publisher == (authorKey ?? publisher),
              (authorKey == nil || (package.manifest.isPHK && package.manifest.action == (action ?? "web.offline") && package.manifest.authorName == authorName &&
                package.manifest.name == name && package.manifest.summary == summary)),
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
        package.marketVersion = displayVersion
        return package
    }

    private static func hex(_ digest: SHA256.Digest) -> String {
        digest.map { String(format: "%02x", $0) }.joined()
    }
}

enum MarketError: LocalizedError {
    case catalog, package, incompatible, platform, missing, address, response, legacyWorker
    var errorDescription: String? {
        switch self {
        case .catalog: return L10n.text("插件市场目录的签名或内容无效。")
        case .package: return L10n.text("插件包与市场记录不一致，请重新获取完整的市场文件。")
        case .platform: return L10n.text("此应用不支持当前平台。")
        case .incompatible: return L10n.text("请先更新快乐马，再安装此插件。")
        case .address: return L10n.text("请输入有效的 HTTPS 市场地址。")
        case .response: return L10n.text("下载失败，请检查市场地址或稍后重试。")
        case .legacyWorker: return L10n.text("请先安装或更新独立的防止休眠插件。")
        case .missing: return L10n.text("请选择包含 catalog.json 的本地市场目录。")
        }
    }
}

struct PluginMarket: Codable {
    let schema: Int
    var entries: [MarketEntry]
    // The signed first page pins subsequent pages by their exact envelope hash.
    var pages: [String]? = nil
    var searchCatalogHash: String? = nil
    static let pageSize = 20
    static let catalogLimit = 8 * 1024 * 1024
    static let storeDirectory = RepositorySource.github.store

    func matching(_ query: String, selected: String?, limit: Int) -> [MarketEntry] {
        Array(entries.lazy.filter { entry in
            if let selected { return entry.id == selected }
            return query.isEmpty || entry.matches(query)
        }.prefix(limit))
    }

    static func fetchPage(_ digest: String, from source: RepositorySource, key: Data,
                          session: URLSession = .shared) async throws -> [MarketEntry] {
        let file = try await download("page-" + digest + ".json", from: source.store,
                                      limit: 256 * 1024, session: session)
        defer { try? FileManager.default.removeItem(at: file) }
        let bytes = try Data(contentsOf: file)
        guard SHA256.hash(data: bytes).map({ String(format: "%02x", $0) }).joined() == digest else {
            throw MarketError.catalog
        }
        let page = try decode(bytes, key: key)
        guard page.pages == nil, page.entries.count <= pageSize else { throw MarketError.catalog }
        return page.entries
    }

    mutating func appendPage(_ next: [MarketEntry], digest: String) throws {
        guard pages?.first == digest, Set(entries.map(\.id)).isDisjoint(with: next.map(\.id)) else {
            throw MarketError.catalog
        }
        entries.append(contentsOf: next)
        pages?.removeFirst()
    }
    static let directoryKey = Data(base64Encoded: "OIoQvKKuZaozFbYqsGiFLfW23GjI2G6dta6oV3NXyNY=")!

    static var hostBuild: Int {
        Int(Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "") ?? 0
    }

    static func onlineDirectory(_ text: String) throws -> URL {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let url = URL(string: trimmed), url.scheme?.lowercased() == "https",
              let host = url.host, !host.isEmpty, url.user == nil, url.password == nil,
              url.query == nil, url.fragment == nil else { throw MarketError.address }
        return url.lastPathComponent == "catalog.json" ? url.deletingLastPathComponent() : url
    }

    private struct NoPagedIndex: Error {}

    // Repositories without a paged snapshot continue to serve the signed full catalog.
    static func browse(source: RepositorySource, key: Data, session: URLSession = .shared) async throws -> Self {
        do {
            let file = try await download("browse.json", from: source.store, limit: 256 * 1024, session: session)
            defer { try? FileManager.default.removeItem(at: file) }
            return try decode(Data(contentsOf: file), key: key)
        } catch is NoPagedIndex {
            return try await fetch(directory: source.store, key: key, session: session)
        }
    }

    static func fetch(directory: URL, key: Data, session: URLSession = .shared, expectedHash: String? = nil) async throws -> Self {
        if directory.isFileURL { return try load(directory: directory, key: key) }
        let file = try await download("catalog.json", from: directory, limit: Int64(catalogLimit), session: session)
        defer { try? FileManager.default.removeItem(at: file) }
        let bytes = try Data(contentsOf: file)
        if let expectedHash {
            let hash = SHA256.hash(data: bytes).map { String(format: "%02x", $0) }.joined()
            guard hash == expectedHash else { throw MarketError.catalog }
        }
        return try decode(bytes, key: key)
    }

    static func download(_ filename: String, from directory: URL, limit: Int64, session: URLSession,
                         progress: Progress? = nil) async throws -> URL {
        let base = try onlineDirectory(directory.absoluteString)
        let request = URLRequest(url: base.appendingPathComponent(filename), cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: filename.hasSuffix(".json") ? 5 : 15)
        let (file, response) = try await session.download(for: request, delegate: MarketDownloadLimit(limit: limit, progress: progress))
        do {
            if filename == "browse.json", (response as? HTTPURLResponse)?.statusCode == 404 {
                throw NoPagedIndex()
            }
            guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode),
                  http.url?.scheme?.lowercased() == "https" else { throw MarketError.response }
            let size = try file.resourceValues(forKeys: [.fileSizeKey]).fileSize
            guard let size, size > 0, Int64(size) <= limit else { throw MarketError.package }
            return file
        } catch {
            try? FileManager.default.removeItem(at: file)
            throw error
        }
    }

    static func load(directory: URL, key: Data) throws -> Self {
        let file = directory.appendingPathComponent("catalog.json")
        guard FileManager.default.fileExists(atPath: file.path) else { throw MarketError.missing }
        let handle = try FileHandle(forReadingFrom: file)
        defer { try? handle.close() }
        let data = try handle.read(upToCount: catalogLimit + 1) ?? Data()
        return try decode(data, key: key)
    }

    static func decode(_ data: Data, key: Data, client: MarketClient = .current) throws -> Self {
        struct Signed: Decodable { let catalog: Data; let signature: Data }
        guard data.count <= catalogLimit,
              let signed = try? JSONDecoder().decode(Signed.self, from: data) else { throw MarketError.catalog }
        func verifies(_ trustedKey: Data) -> Bool {
            guard let signer = try? Curve25519.Signing.PublicKey(rawRepresentation: trustedKey) else { return false }
            return signer.isValidSignature(signed.signature, for: signed.catalog)
        }
        let direct = verifies(key)
        guard direct || (key == PluginManager.samplePublisher && verifies(directoryKey)),
              let market = try? JSONDecoder().decode(Self.self, from: signed.catalog),
              market.schema == 1, market.entries.count <= 5000,
              direct || market.entries.allSatisfy({ $0.authorKey != nil }) else { throw MarketError.catalog }
        if let pages = market.pages {
            guard market.entries.count <= pageSize, pages.count <= 249, Set(pages).count == pages.count,
                  pages.allSatisfy({ $0.utf8.count == 64 && $0.allSatisfy("0123456789abcdef".contains) }) else {
                throw MarketError.catalog
            }
        }
        var seen = Set<String>()
        let chars = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-_.")
        let visible = market.entries.filter { client.supports($0) }
        for entry in visible {
            guard UUID(uuidString: entry.id)?.uuidString.lowercased() == entry.id, seen.insert(entry.id).inserted,
                  entry.build > 0, entry.minimumHostBuild > 0,
                  entry.action == nil || (entry.authorKey != nil && ["native.toggle", "native.window"].contains(entry.action!) && entry.minimumHostBuild >= 24), (1...600_000_000).contains(entry.size),
                  (entry.authorKey == nil ? entry.filename.hasSuffix(".hhplugin") : (entry.authorKey?.count == 32 && entry.authorName?.isEmpty == false && entry.filename.hasSuffix(".phk") && entry.minimumHostBuild >= 20)), !entry.filename.hasPrefix("."), entry.filename.count <= 180,
                  entry.filename.unicodeScalars.allSatisfy(chars.contains),
                  [entry.sha256, entry.receiptSHA256].allSatisfy({ $0.utf8.count == 64 && $0.utf8.allSatisfy { (48...57).contains($0) || (97...102).contains($0) } }),
                  [entry.name, entry.summary].allSatisfy({ Set($0.keys) == ["en","zh-Hans"] && $0.values.allSatisfy { !$0.isEmpty && $0.count <= 240 } })
            else { throw MarketError.catalog }
        }
        return Self(schema: market.schema, entries: visible, pages: market.pages, searchCatalogHash: market.searchCatalogHash)
    }
}

private final class MarketDownloadLimit: NSObject, URLSessionDownloadDelegate {
    let limit: Int64
    let progress: Progress?
    private var receivedObservation: NSKeyValueObservation?
    init(limit: Int64, progress: Progress?) {
        self.limit = limit
        self.progress = progress
    }

    func urlSession(_ session: URLSession, didCreateTask task: URLSessionTask) {
        guard let progress else { return }
        // Completion-handler downloads may omit didWriteData callbacks.
        receivedObservation = task.observe(\.countOfBytesReceived, options: [.new]) { [limit] task, _ in
            if task.countOfBytesReceived > limit { task.cancel() }
            else { progress.completedUnitCount = task.countOfBytesReceived }
        }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) {
        completionHandler(request.url?.scheme?.lowercased() == "https" ? request : nil)
    }

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didWriteData bytesWritten: Int64,
                    totalBytesWritten: Int64, totalBytesExpectedToWrite: Int64) {
        if totalBytesWritten > limit || totalBytesExpectedToWrite > limit {
            downloadTask.cancel()
        }
    }

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didFinishDownloadingTo location: URL) {}
}
