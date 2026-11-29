import Foundation
import CryptoKit
import Security

func authorKey() throws -> Curve25519.Signing.PrivateKey {
    let query: [String: Any] = [
        kSecClass as String: kSecClassGenericPassword,
        kSecAttrService as String: "local.niuma.plugin-author",
        kSecAttrAccount as String: "ed25519-v1"
    ]
    var lookup = query
    lookup[kSecReturnData as String] = true
    var result: CFTypeRef?
    let status = SecItemCopyMatching(lookup as CFDictionary, &result)
    if status == errSecSuccess, let bytes = result as? Data {
        return try Curve25519.Signing.PrivateKey(rawRepresentation: bytes)
    }
    guard status == errSecItemNotFound else { throw NSError(domain: NSOSStatusErrorDomain, code: Int(status)) }
    let key = Curve25519.Signing.PrivateKey()
    var insert = query
    insert[kSecValueData as String] = key.rawRepresentation
    insert[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
    let added = SecItemAdd(insert as CFDictionary, nil)
    guard added == errSecSuccess else { throw NSError(domain: NSOSStatusErrorDomain, code: Int(added)) }
    return key
}

import AppKit
import SwiftUI
import UniformTypeIdentifiers

struct PluginAuthorView: View {
    let sample: PluginPackage?
    private typealias LocalState = SwiftUI.State
    @LocalState private var document = newTemplate()
    @LocalState private var message: String?

    private static func newTemplate() -> String {
        let manifest = PluginManifest(format: 2, id: UUID().uuidString.lowercased(), build: 1,
                                      name: ["en": "My Keep Awake", "zh-Hans": "我的防止休眠"],
                                      summary: ["zh-Hans": "打开开关后，让 Mac 在闲置时保持唤醒和亮屏。",
                                                "en": "Turn on the switch to keep your Mac and display awake while idle."],
                                      action: "process.toggle", permissions: ["power.assertions"])
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return (try? String(decoding: encoder.encode(manifest), as: UTF8.self)) ?? ""
    }

    // Editable descriptors omit the Mach-O bytes; the exported package contains them.
    private func authorManifest(_ data: Data) throws -> PluginManifest {
        guard var fields = try JSONSerialization.jsonObject(with: data) as? [String: Any] else { throw PluginError.invalid }
        if fields["format"] as? Int == 2 {
            guard let sample, let program = sample.manifest.program else { throw PluginError.worker }
            let encoded = program.base64EncodedString()
            if let existing = fields["program"], existing as? String != encoded { throw PluginError.unreviewed }
            fields["program"] = encoded
            fields["review"] = sample.bytes.base64EncodedString()
            return try PluginPackage.parseManifest(JSONSerialization.data(withJSONObject: fields))
        }
        return try PluginPackage.parseManifest(data)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(L10n.text("制作防止休眠插件")).font(.title2.bold())
            Text(L10n.text("填写中英文工具名称和描述。更新时沿用原 ID，并增加构建号。"))
                .foregroundStyle(.secondary)
            TextEditor(text: $document).font(.system(.body, design: .monospaced))
                .border(Color.secondary.opacity(0.3))
            HStack {
                Button(L10n.text("打开描述…")) { perform {
                    let panel = NSOpenPanel()
                    panel.allowedContentTypes = [.json]
                    guard panel.runModal() == .OK, let url = panel.url else { return }
                    let handle = try FileHandle(forReadingFrom: url)
                    defer { try? handle.close() }
                    let data = try handle.read(upToCount: PluginPackage.sizeLimit + 1) ?? Data()
                    _ = try authorManifest(data)
                    document = String(decoding: data, as: UTF8.self)
                } }
                Button(L10n.text("保存描述…")) { perform {
                    let data = Data(document.utf8)
                    try authorManifest(data).validateSummary()
                    if let url = destination(ext: "json") { try data.write(to: url, options: .atomic) }
                } }
                Spacer()
                Button(L10n.text("导出插件…")) { perform {
                    let manifest = try authorManifest(Data(document.utf8))
                    try manifest.validateSummary()
                    guard manifest.id.lowercased() != PluginManifest.keepAwakeID else { throw PluginError.publisher }
                    guard let url = destination(ext: "hhplugin") else { return }
                    let data = try PluginPackage.sign(manifest, with: authorKey())
                    _ = try PluginPackage.decode(data)
                    try data.write(to: url, options: .atomic)
                    message = L10n.text("已导出，可从应用管理中安装。")
                } }.buttonStyle(.borderedProminent)
            }
            if let message { Text(message).font(.callout).textSelection(.enabled) }
        }
        .padding(20).frame(minWidth: 520, minHeight: 350)
    }

    private func destination(ext: String) -> URL? {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = "MyKeepAwake." + ext
        panel.allowedContentTypes = [UTType(filenameExtension: ext) ?? .data]
        return panel.runModal() == .OK ? panel.url : nil
    }

    private func perform(_ work: () throws -> Void) {
        message = nil
        do { try work() } catch { message = error.localizedDescription }
    }
}
