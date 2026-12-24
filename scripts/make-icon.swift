// Draws the app icon and writes Resources/AppIcon.icns. Run: swift scripts/make-icon.swift
// Only needed when the icon changes; build.sh copies the finished .icns.
import AppKit

// The fan, in the coordinates of the 300 x 403 source picture (y down).
let fanSize = CGSize(width: 300, height: 403)

/// Arc through `from` and `to` whose middle is `sagitta` above the chord (negative: below).
func addArc(_ path: CGMutablePath, from: CGPoint, to: CGPoint, sagitta: CGFloat) {
    let half = (to.x - from.x) / 2, mid = (from.x + to.x) / 2
    let steps = 200
    let s = abs(sagitta), r = (half * half + s * s) / (2 * s)
    let up: CGFloat = sagitta > 0 ? -1 : 1
    let center = CGPoint(x: mid, y: from.y + up * (s - r))
    let a0 = atan2(from.y - center.y, from.x - center.x)
    // Walk from `from` to `to` through the arc's middle.
    let aMid = up < 0 ? -CGFloat.pi / 2 : CGFloat.pi / 2
    var d = aMid - a0
    while d > .pi { d -= 2 * .pi }
    while d < -.pi { d += 2 * .pi }
    for i in 1...steps {
        let a = a0 + 2 * d * CGFloat(i) / CGFloat(steps)
        path.addLine(to: CGPoint(x: center.x + r * cos(a), y: center.y + r * sin(a)))
    }
}

let dome = CGMutablePath()
dome.move(to: CGPoint(x: 6, y: 183))
addArc(dome, from: CGPoint(x: 6, y: 183), to: CGPoint(x: 294, y: 183), sagitta: 181)
addArc(dome, from: CGPoint(x: 294, y: 183), to: CGPoint(x: 6, y: 183), sagitta: 54)
dome.closeSubpath()

let lens = CGMutablePath()
lens.move(to: CGPoint(x: 19, y: 214))
addArc(lens, from: CGPoint(x: 19, y: 214), to: CGPoint(x: 281, y: 214), sagitta: 59)
addArc(lens, from: CGPoint(x: 281, y: 214), to: CGPoint(x: 19, y: 214), sagitta: -77)
lens.closeSubpath()
let handle = CGPath(rect: CGRect(x: 129, y: 280, width: 42, height: 121), transform: nil)
let fanBody = lens.union(handle)

func render(_ px: Int) -> Data {
    let space = CGColorSpace(name: CGColorSpace.sRGB)!
    let ctx = CGContext(data: nil, width: px, height: px, bitsPerComponent: 8, bytesPerRow: 0, space: space,
                        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    func rgb(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, _ a: CGFloat = 1) -> CGColor {
        CGColor(colorSpace: space, components: [r / 255, g / 255, b / 255, a])!
    }
    let k = CGFloat(px) / 1024
    ctx.scaleBy(x: k, y: k)

    // macOS icon tile: 824 pt rounded square centred on a 1024 pt canvas.
    let tile = CGPath(roundedRect: CGRect(x: 100, y: 100, width: 824, height: 824),
                      cornerWidth: 185, cornerHeight: 185, transform: nil)
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -10 * k), blur: 20 * k, color: rgb(0, 0, 0, 0.3))
    ctx.addPath(tile)
    ctx.setFillColor(rgb(226, 226, 230))
    ctx.fillPath()
    ctx.restoreGState()
    ctx.saveGState()
    ctx.addPath(tile)
    ctx.clip()
    let gradient = CGGradient(colorsSpace: space, colors: [rgb(240, 240, 243), rgb(208, 209, 215)] as CFArray,
                              locations: [0, 1])!
    ctx.drawLinearGradient(gradient, start: CGPoint(x: 0, y: 924), end: CGPoint(x: 0, y: 100), options: [])
    ctx.restoreGState()

    // Fan, 640 pt high (a little larger in tiny icons), centred, y flipped to match the source picture.
    let s = (px <= 32 ? 740 : 640) / fanSize.height
    ctx.translateBy(x: 512 - fanSize.width * s / 2, y: 512 + fanSize.height * s / 2)
    ctx.scaleBy(x: s, y: -s)
    ctx.setLineJoin(.miter)
    ctx.setStrokeColor(rgb(0, 0, 0))
    ctx.setLineWidth(max(4, 0.25 / (k * s)))  // keep a hint of the outline at small sizes
    for (path, fill) in [(dome as CGPath, rgb(225, 32, 38)), (fanBody, rgb(255, 255, 255))] {
        ctx.addPath(path)
        ctx.setFillColor(fill)
        ctx.drawPath(using: .fillStroke)
    }
    return NSBitmapImageRep(cgImage: ctx.makeImage()!).representation(using: .png, properties: [:])!
}

let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
let set = FileManager.default.temporaryDirectory.appendingPathComponent("AppClan-\(UUID().uuidString).iconset")
try FileManager.default.createDirectory(at: set, withIntermediateDirectories: true)
defer { try? FileManager.default.removeItem(at: set) }
for size in [16, 32, 128, 256, 512] {
    try render(size).write(to: set.appendingPathComponent("icon_\(size)x\(size).png"))
    try render(size * 2).write(to: set.appendingPathComponent("icon_\(size)x\(size)@2x.png"))
}
let out = root.appendingPathComponent("Resources/AppIcon.icns")
let tool = Process()
tool.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
tool.arguments = ["-c", "icns", set.path, "-o", out.path]
try tool.run()
tool.waitUntilExit()
guard tool.terminationStatus == 0 else { fatalError("iconutil failed") }
print("OK: \(out.path)")
