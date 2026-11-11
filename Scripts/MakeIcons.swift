import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

let cow = CGMutablePath()
cow.move(to: CGPoint(x: 33, y: 67))
cow.addQuadCurve(to: CGPoint(x: 17, y: 88), control: CGPoint(x: 18, y: 70))
cow.addQuadCurve(to: CGPoint(x: 16, y: 62), control: CGPoint(x: 7, y: 79))
cow.addQuadCurve(to: CGPoint(x: 4, y: 61), control: CGPoint(x: 9, y: 65))
cow.addQuadCurve(to: CGPoint(x: 27, y: 47), control: CGPoint(x: 6, y: 47))
cow.addQuadCurve(to: CGPoint(x: 50, y: 16), control: CGPoint(x: 27, y: 16))
cow.addQuadCurve(to: CGPoint(x: 73, y: 47), control: CGPoint(x: 73, y: 16))
cow.addQuadCurve(to: CGPoint(x: 96, y: 61), control: CGPoint(x: 94, y: 47))
cow.addQuadCurve(to: CGPoint(x: 84, y: 62), control: CGPoint(x: 91, y: 65))
cow.addQuadCurve(to: CGPoint(x: 83, y: 88), control: CGPoint(x: 93, y: 79))
cow.addQuadCurve(to: CGPoint(x: 67, y: 67), control: CGPoint(x: 82, y: 70))
cow.addQuadCurve(to: CGPoint(x: 33, y: 67), control: CGPoint(x: 50, y: 74))
cow.closeSubpath()
cow.addEllipse(in: CGRect(x: 36, y: 47, width: 6, height: 6))
cow.addEllipse(in: CGRect(x: 58, y: 47, width: 6, height: 6))
cow.addRoundedRect(in: CGRect(x: 36, y: 27, width: 28, height: 12), cornerWidth: 6, cornerHeight: 6)

func render(_ pixels: Int, to url: URL, appIcon: Bool) throws {
    guard let context = CGContext(data: nil, width: pixels, height: pixels, bitsPerComponent: 8,
                                  bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else {
        throw CocoaError(.fileWriteUnknown)
    }
    let scale = CGFloat(pixels) / 100
    context.scaleBy(x: scale, y: scale)
    if appIcon {
        context.setFillColor(gray: 0.97, alpha: 1)
        context.addPath(CGPath(roundedRect: CGRect(x: 6, y: 6, width: 88, height: 88),
                               cornerWidth: 20, cornerHeight: 20, transform: nil))
        context.fillPath()
        context.translateBy(x: 13, y: 12)
        context.scaleBy(x: 0.74, y: 0.74)
    }
    context.setFillColor(gray: 0, alpha: 1)
    context.addPath(cow)
    context.fillPath(using: .evenOdd)
    guard let image = context.makeImage(),
          let output = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil) else {
        throw CocoaError(.fileWriteUnknown)
    }
    CGImageDestinationAddImage(output, image, nil)
    guard CGImageDestinationFinalize(output) else { throw CocoaError(.fileWriteUnknown) }
}

let iconset = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
for size in [16, 32, 128, 256, 512] {
    try render(size, to: iconset.appendingPathComponent("icon_\(size)x\(size).png"), appIcon: true)
    try render(size * 2, to: iconset.appendingPathComponent("icon_\(size)x\(size)@2x.png"), appIcon: true)
}
try render(36, to: URL(fileURLWithPath: CommandLine.arguments[2]), appIcon: false)
