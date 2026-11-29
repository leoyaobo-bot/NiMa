import SwiftUI

@main struct PluginIconTests {
    @MainActor static func main() async throws {
        _ = NSApplication.shared
        let root = URL(fileURLWithPath: CommandLine.arguments[1])
        let data = try Data(contentsOf: root.appending(path: "icon.png"))
        let store = root.appending(path: "installed")
        for name in ["web", "switch", "window", "updated", "removed"] {
            let package = try PluginPackage.readDropped([root.appending(path: name + ".phk")])
            let manager = PluginManager(directory: store)
            try await manager.installFromPanel(package)
            let reopened = PluginManager(directory: store)
            let saved = reopened.store.items.first { $0.id == package.id }!.package
            // Render the same glyph used by the menu (16 pt) and installed list (36 pt).
            for size: CGFloat in [16, 36] {
                let glyph = PluginIcon(package: saved, size: size) { Color.blue.frame(width: size, height: size) }
                let bitmap = NSBitmapImageRep(cgImage: ImageRenderer(content: glyph).cgImage!)
                let center = bitmap.colorAt(x: bitmap.pixelsWide / 2, y: bitmap.pixelsHigh / 2)!.usingColorSpace(.sRGB)!
                switch name {
                case "removed": precondition(center.blueComponent > center.redComponent)
                case "updated": precondition(center.greenComponent > center.redComponent)
                default: precondition(center.redComponent > center.greenComponent)
                }
            }
            if name == "removed" {
                precondition(saved.iconImage == nil)
            } else {
                let expected = name == "updated" ? try Data(contentsOf: root.appending(path: "second.png")) : data
                precondition(saved.manifest.iconPNG == expected && saved.iconImage != nil)
            }
        }
        print("Installed all three formats, reloaded offline, changed and removed the signed icon.")
    }
}
