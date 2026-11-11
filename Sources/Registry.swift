import Foundation

struct Action: Codable {
    let id: String
    let title: String
    let extensions: [String]?
    let website: URL?
    let application: String?

    func matches(_ files: [URL]) -> Bool {
        guard let extensions, !files.isEmpty else { return false }
        return files.allSatisfy {
            $0.isFileURL && extensions.contains($0.pathExtension.lowercased())
        }
    }
}

struct Plugin: Codable {
    let apiVersion: Int
    let id: String
    let name: String
    let version: Int
    let actions: [Action]
    var enabled: Bool?
}

struct MatchedAction {
    let plugin: Plugin
    let action: Action
    var key: [String] { [plugin.id, action.id] }
}

struct Registry: Codable {
    var folders: [URL] = []
    var plugins: [Plugin] = []

    static var location: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support/NiumaAssistant/registry.json")
    }

    static func read(from url: URL = location) throws -> Self {
        do { return try JSONDecoder().decode(Self.self, from: Data(contentsOf: url)) }
        catch let error as CocoaError where error.code == .fileReadNoSuchFile { return Self() }
    }

    func save(to url: URL = location) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try JSONEncoder().encode(self).write(to: url, options: .atomic)
    }

    mutating func install(_ data: Data) throws {
        var plugin = try JSONDecoder().decode(Plugin.self, from: data)
        guard plugin.apiVersion == 1, plugin.version > 0, Self.identifier(plugin.id),
              !plugin.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              !plugin.actions.isEmpty, Set(plugin.actions.map(\.id)).count == plugin.actions.count,
              plugin.actions.allSatisfy(Self.valid) else {
            throw RegistryError.invalid
        }
        if let index = plugins.firstIndex(where: { $0.id == plugin.id }) {
            guard plugins[index].version < plugin.version else { throw RegistryError.version }
            plugin.enabled = plugins[index].enabled
            plugins[index] = plugin
        } else {
            plugin.enabled = true
            plugins.append(plugin)
        }
    }

    func actions(for files: [URL]) -> [MatchedAction] {
        plugins.filter { $0.enabled != false }.flatMap { plugin in
            plugin.actions.filter { $0.matches(files) }.map { MatchedAction(plugin: plugin, action: $0) }
        }
    }

    private static func identifier(_ value: String) -> Bool {
        value.range(of: #"^[A-Za-z0-9][A-Za-z0-9._-]*$"#, options: .regularExpression) != nil
    }

    private static func valid(_ action: Action) -> Bool {
        guard identifier(action.id), !action.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return false }
        if let website = action.website {
            return website.scheme == "https" && website.host?.isEmpty == false
                && website.user == nil && website.password == nil
                && action.extensions == nil && action.application == nil
        }
        guard let application = action.application, identifier(application),
              let extensions = action.extensions, !extensions.isEmpty else { return false }
        return extensions.allSatisfy { $0.range(of: #"^[a-z0-9]+$"#, options: .regularExpression) != nil }
    }
}

enum RegistryError: LocalizedError {
    case invalid, version
    var errorDescription: String? {
        switch self {
        case .invalid: "插件清单无效或接口版本不受支持。"
        case .version: "请选择版本号更高的插件清单。"
        }
    }
}

struct FinderRequest: Codable {
    let files: [URL]
    let plugin: String?
    let action: String?
}
