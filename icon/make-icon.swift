// Regenerate: swift icon/make-icon.swift && iconutil -c icns icon/AppIcon.iconset -o AppIcon.icns
import AppKit

func render(_ px: Int) -> Data {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px, bitsPerSample: 8,
                               samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                               bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    let s = CGFloat(px) / 1024
    NSGraphicsContext.current!.cgContext.scaleBy(x: s, y: s)

    // Body: Apple's 824pt rounded square on a 1024 canvas
    let body = NSBezierPath(roundedRect: NSRect(x: 100, y: 100, width: 824, height: 824), xRadius: 185, yRadius: 185)
    NSGradient(starting: NSColor(red: 0.16, green: 0.18, blue: 0.24, alpha: 1),
               ending: NSColor(red: 0.05, green: 0.06, blue: 0.09, alpha: 1))!.draw(in: body, angle: -90)

    // Video: camera symbol, left side
    let cfg = NSImage.SymbolConfiguration(pointSize: 300, weight: .medium)
        .applying(.init(paletteColors: [.white]))
    let cam = NSImage(systemSymbolName: "video.fill", accessibilityDescription: nil)!.withSymbolConfiguration(cfg)!
    let w: CGFloat = 400, h = w * cam.size.height / cam.size.width
    cam.draw(in: NSRect(x: 170, y: 512 - h / 2, width: w, height: h))

    // Audio: three meter bars, right side
    let bars: [(CGFloat, NSColor)] = [(300, .systemGreen), (440, .systemYellow), (580, .systemRed)]
    for (i, (height, color)) in bars.enumerated() {
        color.setFill()
        NSBezierPath(roundedRect: NSRect(x: 630 + CGFloat(i) * 80, y: 222, width: 56, height: height),
                     xRadius: 14, yRadius: 14).fill()
    }
    return rep.representation(using: .png, properties: [:])!
}

let dir = URL(fileURLWithPath: CommandLine.arguments[0]).deletingLastPathComponent().appendingPathComponent("AppIcon.iconset")
try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
for base in [16, 32, 128, 256, 512] {
    try! render(base).write(to: dir.appendingPathComponent("icon_\(base)x\(base).png"))
    try! render(base * 2).write(to: dir.appendingPathComponent("icon_\(base)x\(base)@2x.png"))
}
