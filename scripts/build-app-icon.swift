import AppKit
import CoreGraphics
import Foundation

// NiMa's existing monogram, traced from the original mark. Keep its geometry
// consistent with HorseMenu.pdf; only the application icon's surface changes.
let outline: [(CGFloat, CGFloat)] = [
    (300, 290), (405, 290), (329, 428), (567, 428), (567, 326), (676, 326),
    (676, 428), (921, 428), (848, 290), (954, 290), (1031, 432), (972, 528),
    (675, 528), (675, 630), (897, 630), (942, 676), (923, 897), (865, 956),
    (314, 956), (364, 849), (809, 849), (818, 736), (568, 736), (568, 528),
    (273, 528), (217, 432)
]
let directory = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
let iconset = directory.appendingPathComponent("NiMa.iconset", isDirectory: true)
try FileManager.default.createDirectory(at: iconset, withIntermediateDirectories: true)
let colors = CGColorSpaceCreateDeviceRGB()
func color(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, _ a: CGFloat = 1) -> CGColor {
    CGColor(colorSpace: colors, components: [r / 255, g / 255, b / 255, a])!
}
func render(_ size: Int, to destination: URL) throws {
    let context = CGContext(data: nil, width: size, height: size, bitsPerComponent: 8,
                            bytesPerRow: 0, space: colors,
                            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    context.scaleBy(x: CGFloat(size) / 1024, y: CGFloat(size) / 1024)
    context.setAllowsAntialiasing(true)
    context.setShouldAntialias(true)
    let tile = CGPath(roundedRect: CGRect(x: 96, y: 96, width: 832, height: 832),
                      cornerWidth: 184, cornerHeight: 184, transform: nil)
    context.saveGState()
    context.setShadow(offset: CGSize(width: 0, height: -6), blur: 16, color: color(0, 0, 0, 0.15))
    context.addPath(tile)
    context.setFillColor(color(29, 31, 34))
    context.fillPath()
    context.restoreGState()
    context.saveGState()
    context.addPath(tile)
    context.clip()
    let gradient = CGGradient(colorsSpace: colors,
                              colors: [color(52, 54, 57), color(29, 31, 34)] as CFArray,
                              locations: [0, 1])!
    context.drawLinearGradient(gradient, start: CGPoint(x: 512, y: 928),
                                end: CGPoint(x: 512, y: 96), options: [])
    context.restoreGState()
    context.addPath(tile)
    context.setStrokeColor(color(160, 164, 170, 0.22))
    context.setLineWidth(2)
    context.strokePath()
    let scale: CGFloat = 584 / 814
    context.addLines(between: outline.map {
        CGPoint(x: 512 + ($0.0 - 624) * scale, y: 512 - ($0.1 - 623) * scale)
    })
    context.closePath()
    context.setFillColor(color(246, 241, 230))
    context.fillPath()
    let bitmap = NSBitmapImageRep(cgImage: context.makeImage()!)
    try bitmap.representation(using: .png, properties: [:])!.write(to: destination)
}
for size in [16, 32, 128, 256, 512] {
    try render(size, to: iconset.appendingPathComponent("icon_\(size)x\(size).png"))
    try render(size * 2, to: iconset.appendingPathComponent("icon_\(size)x\(size)@2x.png"))
}
try render(1024, to: directory.appendingPathComponent("NiMa.png"))
print(iconset.path)
