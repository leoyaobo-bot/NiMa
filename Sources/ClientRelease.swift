import Foundation
import CryptoKit

struct ClientRelease: Codable {
    enum Status { case current, recommended, required }
    let version: String
    let build, minimumBuild: Int
    let notes: [String: String]
    let downloadURL: URL
    let sha256: String

    func status(for installed: Int) -> Status {
        if installed >= build { return .current }
        return installed < minimumBuild ? .required : .recommended
    }

    var valid: Bool {
        build > 0 && (0...build).contains(minimumBuild) &&
        version.range(of: #"^[0-9]+(\.[0-9]+){1,3}$"#, options: .regularExpression) != nil &&
        ["zh-Hans","en"].allSatisfy { notes[$0]?.isEmpty == false } &&
        sha256.utf8.count == 64 && sha256.allSatisfy { "0123456789abcdef".contains($0) } &&
        ["NiMa", "NiuMa", "HappyHorse-Releases"].contains(where: {
            downloadURL.absoluteString.hasPrefix("https://github.com/leoyaobo-bot/\($0)/releases/download/")
        }) &&
        downloadURL.standardized == downloadURL && downloadURL.query == nil && downloadURL.fragment == nil &&
        downloadURL.pathComponents.count == 7 && downloadURL.pathExtension == "dmg"
    }
}

struct ReleaseFeed: Decodable {
    enum Invalid: Error { case manifest }
    let schema: Int
    let channel: String
    let release: ClientRelease?

    static func canonical(_ manifest: [String: Any]) throws -> Data {
        try JSONSerialization.data(withJSONObject: manifest, options: [.sortedKeys, .withoutEscapingSlashes])
    }

    static func verify(_ bytes: Data, channel: String, key: Data) throws -> Self {
        guard bytes.count <= 65536,
              let envelope = try JSONSerialization.jsonObject(with: bytes) as? [String: Any],
              let manifest = envelope["manifest"] as? [String: Any], manifest["release"] != nil,
              let encoded = envelope["signature"] as? String, let signature = Data(base64Encoded: encoded)
        else { throw Invalid.manifest }
        let payload = try canonical(manifest)
        let signer = try Curve25519.Signing.PublicKey(rawRepresentation: key)
        guard signer.isValidSignature(signature, for: payload) else { throw Invalid.manifest }
        let feed = try JSONDecoder().decode(Self.self, from: payload)
        guard feed.schema == 1, feed.channel == channel, feed.release?.valid != false else { throw Invalid.manifest }
        return feed
    }
}
