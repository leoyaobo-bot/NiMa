import Foundation
import CryptoKit
import Security

// Compile with Sources/ClientRelease.swift. Only the public key leaves the Keychain helper.
@main struct FeedSigner {
    static func key(create: Bool) throws -> Curve25519.Signing.PrivateKey {
        let identity: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: "Happy Horse Client Update Feed",
            kSecAttrAccount as String: "ed25519-v1"
        ]
        var query = identity
        query[kSecReturnData as String] = true
        var item: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &item)
        if status == errSecSuccess, let data = item as? Data {
            return try Curve25519.Signing.PrivateKey(rawRepresentation: data)
        }
        guard create, status == errSecItemNotFound else { throw NSError(domain: NSOSStatusErrorDomain, code: Int(status)) }
        let signer = Curve25519.Signing.PrivateKey()
        var entry = identity
        entry[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
        entry[kSecValueData as String] = signer.rawRepresentation
        let inserted = SecItemAdd(entry as CFDictionary, nil)
        guard inserted == errSecSuccess else { throw NSError(domain: NSOSStatusErrorDomain, code: Int(inserted)) }
        return signer
    }

    static func main() throws {
        let args = Array(CommandLine.arguments.dropFirst())
        if args == ["public-key"] {
            print(try key(create: true).publicKey.rawRepresentation.base64EncodedString())
            return
        }
        guard args.count == 4, args[0] == "sign", ["stable","test"].contains(args[1]) else { throw ReleaseFeed.Invalid.manifest }
        let signer = try key(create:false)
        let data = try Data(contentsOf: URL(fileURLWithPath: args[2]))
        guard let manifest = try JSONSerialization.jsonObject(with:data) as? [String: Any] else { throw ReleaseFeed.Invalid.manifest }
        let signature = try signer.signature(for: ReleaseFeed.canonical(manifest))
        let envelope = try JSONSerialization.data(withJSONObject:["manifest":manifest,"signature":signature.base64EncodedString()],options:[.prettyPrinted,.sortedKeys,.withoutEscapingSlashes])
        _ = try ReleaseFeed.verify(envelope,channel:args[1],key:signer.publicKey.rawRepresentation)
        try envelope.write(to:URL(fileURLWithPath: args[3]),options:.atomic)
    }
}
