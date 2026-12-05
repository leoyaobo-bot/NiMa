import Foundation
import CryptoKit

@main struct ClientReleaseTests {
    static func main() throws {
        let key = Curve25519.Signing.PrivateKey()
        let pub = key.publicKey.rawRepresentation
        let url = "https://github.com/leoyaobo-bot/HappyHorse-Releases/releases/download/v0.1.4-test/HappyHorse-0.1.4-build16-arm64.dmg"
        let release: [String: Any] = ["version":"0.1.4", "build":16, "minimumBuild":15, "notes":["zh-Hans":"更新","en":"Update"], "downloadURL":url, "sha256":String(repeating:"a",count:64)]
        func envelope(_ release: Any, channel: String = "test", tamper: Bool = false) throws -> Data {
            var manifest: [String: Any] = ["channel":channel,"schema":1,"release":release]
            let sig = try key.signature(for: ReleaseFeed.canonical(manifest))
            if tamper { manifest["release"] = NSNull() }
            return try JSONSerialization.data(withJSONObject:["manifest":manifest,"signature":sig.base64EncodedString()])
        }
        let feed = try ReleaseFeed.verify(envelope(release), channel:"test", key:pub)
        let item = feed.release!
        precondition(item.status(for:15) == .recommended && item.status(for:14) == .required && item.status(for:16) == .current && item.status(for:17) == .current)
        func rejected(_ data: Data) -> Bool { (try? ReleaseFeed.verify(data,channel:"test",key:pub)) == nil }
        let invalid = try [envelope(release,tamper:true), envelope(release,channel:"stable"), envelope(release.merging(["minimumBuild":17]) { _,v in v }), envelope(release.merging(["downloadURL":"https://example.com/x.dmg"]) { _,v in v })]
        for blob in invalid { precondition(rejected(blob)) }
        for repo in ["NiMa", "NiuMa"] {
            let url = "https://github.com/leoyaobo-bot/\(repo)/releases/download/v0.1.8/HappyHorse-0.1.8-macos-arm64.dmg"
            let feed = try ReleaseFeed.verify(envelope(release.merging(["downloadURL": url]) { _, v in v }), channel: "test", key: pub)
            precondition(feed.release?.downloadURL.absoluteString == url)
        }
        for badURL in [
            "https://github.com/leoyaobo-bot/NiMa-other/releases/download/v0.1.8/app.dmg",
            "https://github.com/other/NiMa/releases/download/v0.1.8/app.dmg",
            "https://github.com.evil.example/leoyaobo-bot/NiMa/releases/download/v0.1.8/app.dmg",
            "https://github.com/leoyaobo-bot/NiMa/releases/download/v0.1.8/app.dmg?token=unexpected",
            "https://github.com/leoyaobo-bot/NiMa/releases/download/v0.1.8/app.dmg#fragment",
            "https://github.com/leoyaobo-bot/NiMa/releases/download/v0.1.8/../app.dmg",
            "http://github.com/leoyaobo-bot/NiMa/releases/download/v0.1.8/app.dmg"
        ] {
            let bytes = try envelope(release.merging(["downloadURL": badURL]) { _, v in v })
            precondition(rejected(bytes))
        }
        let stable = try ReleaseFeed.verify(envelope(NSNull(),channel:"stable"),channel:"stable",key:pub)
        precondition(stable.release == nil)
        print("PASS signed feeds, tampering, channel isolation, download origin and version thresholds")
    }
}
