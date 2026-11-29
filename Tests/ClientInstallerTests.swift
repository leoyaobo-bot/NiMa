import Foundation

// Run with a test-channel 0.1.3 app and its signed-feed 0.1.4 disk image.
@main struct ClientInstallerTests {
    static func main() throws {
        let fm = FileManager.default
        let directory = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try fm.createDirectory(at: directory, withIntermediateDirectories: false)
        defer { try? fm.removeItem(at: directory) }
        let app = directory.appendingPathComponent("Renamed App.app")
        try fm.copyItem(at: URL(fileURLWithPath: CommandLine.arguments[1]), to: app)
        let image = URL(fileURLWithPath: CommandLine.arguments[2])
        let feed = try ReleaseFeed.verify(Data(contentsOf: URL(fileURLWithPath: CommandLine.arguments[3])), channel: "test",
                                          key: Data(base64Encoded: "uqaMddK8gKoFSksyMOUz3YN8QV543ahXz8pHUeKV9V8=")!)
        let release = feed.release!
        func build() throws -> String { try ClientInstaller.info(at: app)["CFBundleVersion"] as? String ?? "" }
        do {
            _ = try ClientInstaller.stage(image: image, release: release, destination: app, channel: "stable", installed: 15)
            fatalError("Wrong-channel package accepted")
        } catch ClientInstaller.Failure.invalidApp {}
        let unchanged = try build()
        precondition(unchanged == "15")
        let staged = try ClientInstaller.stage(image: image, release: release, destination: app, channel: "test", installed: 15)
        defer { staged.clean() }
        try staged.swap()
        let upgraded = try build()
        precondition(upgraded == "16")
        try staged.swap()
        let rolledBack = try build()
        precondition(rolledBack == "15")
        print("PASS wrong channel leaves original intact; renamed app updates and rolls back in place")
    }
}
