// Draws the app icon. Usage: swift Tools/make-icon.swift  (writes Bundle/AppIcon.icns and .png)
import AppKit

func color(_ hex: UInt32, _ alpha: CGFloat = 1) -> CGColor {
    CGColor(srgbRed: CGFloat(hex >> 16 & 255) / 255, green: CGFloat(hex >> 8 & 255) / 255,
            blue: CGFloat(hex & 255) / 255, alpha: alpha)
}

func draw(pixels: Int) -> Data {
    let space = CGColorSpace(name: CGColorSpace.sRGB)!
    let c = CGContext(data: nil, width: pixels, height: pixels, bitsPerComponent: 8, bytesPerRow: 0,
                      space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    c.scaleBy(x: CGFloat(pixels) / 1024, y: CGFloat(pixels) / 1024)

    // Apple's grid: an 824 pt tile centred on a transparent 1024 pt canvas.
    let tile = CGPath(roundedRect: CGRect(x: 100, y: 100, width: 824, height: 824),
                      cornerWidth: 186, cornerHeight: 186, transform: nil)
    c.saveGState()
    c.setShadow(offset: CGSize(width: 0, height: -CGFloat(pixels) / 100), blur: CGFloat(pixels) / 50, color: color(0, 0.3))
    c.addPath(tile); c.setFillColor(color(0x2A2FA8)); c.fillPath()
    c.restoreGState()
    c.saveGState()
    c.addPath(tile); c.clip()
    let gradient = CGGradient(colorsSpace: space, colors: [color(0x2F7BFF), color(0x7A3BEA)] as CFArray, locations: [0, 1])!
    c.drawLinearGradient(gradient, start: CGPoint(x: 100, y: 924), end: CGPoint(x: 924, y: 100), options: [])
    c.restoreGState()

    // An app made of 3 x 3 blocks. The upper right ones break off and disappear.
    func block(_ x: CGFloat, _ y: CGFloat, _ size: CGFloat, _ alpha: CGFloat, turn: CGFloat = 0) {
        c.saveGState()
        c.translateBy(x: x, y: y); c.rotate(by: turn * .pi / 180)
        let r = CGRect(x: -size / 2, y: -size / 2, width: size, height: size)
        c.addPath(CGPath(roundedRect: r, cornerWidth: size * 0.22, cornerHeight: size * 0.22, transform: nil))
        c.setFillColor(color(0xFFFFFF, alpha)); c.fillPath()
        c.restoreGState()
    }
    let step: CGFloat = 164, size: CGFloat = 146
    let left: CGFloat = 316, bottom: CGFloat = 316
    for (column, row) in [(0, 0), (1, 0), (2, 0), (0, 1), (1, 1), (0, 2)] {
    block(left + CGFloat(column) * step, bottom + CGFloat(row) * step, size, 1)
    }
    block(662, 498, 116, 0.88, turn: 10)
    block(498, 662, 116, 0.88, turn: -10)
    block(672, 672, 88, 0.72, turn: 24)
    block(784, 610, 56, 0.55, turn: 38)
    block(610, 784, 56, 0.55, turn: 14)
    block(776, 776, 44, 0.42, turn: 30)
    return NSBitmapImageRep(cgImage: c.makeImage()!).representation(using: .png, properties: [:])!
}

let set = FileManager.default.temporaryDirectory.appendingPathComponent("AppIcon-\(UUID().uuidString).iconset")
try FileManager.default.createDirectory(at: set, withIntermediateDirectories: true)
// No 16 and 32 pixel images: macOS 26 and later put a grey frame around those. It scales the 64 pixel one.
for points in [32, 128, 256, 512] {
    if points > 32 {
        try draw(pixels: points).write(to: set.appendingPathComponent("icon_\(points)x\(points).png"))
    }
    try draw(pixels: points * 2).write(to: set.appendingPathComponent("icon_\(points)x\(points)@2x.png"))
}
try draw(pixels: 1024).write(to: URL(fileURLWithPath: "Bundle/AppIcon.png"))
let iconutil = try Process.run(URL(fileURLWithPath: "/usr/bin/iconutil"),
                               arguments: ["-c", "icns", set.path, "-o", "Bundle/AppIcon.icns"])
iconutil.waitUntilExit()
try FileManager.default.removeItem(at: set)
exit(iconutil.terminationStatus)
