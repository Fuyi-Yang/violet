import AppKit

// Draw once at build time. No image assets or icon tooling to install.
let directory = URL(fileURLWithPath: CommandLine.arguments[1])
try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
for side in [16, 32, 128, 256, 512] {
    for scale in [1, 2] {
        let size = side * scale
        let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: size, pixelsHigh: size,
            bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
            colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        NSGraphicsContext.saveGraphicsState()
        let context = NSGraphicsContext(bitmapImageRep: bitmap)!
        NSGraphicsContext.current = context
        let cg = context.cgContext
        cg.scaleBy(x: CGFloat(size)/100, y: CGFloat(size)/100)
        func ink(_ rgb: Int) -> NSColor {
            NSColor(srgbRed: CGFloat(rgb >> 16) / 255, green: CGFloat((rgb >> 8) & 255) / 255,
                    blue: CGFloat(rgb & 255) / 255, alpha: 1)
        }
        let tile = NSBezierPath(roundedRect: NSRect(x: 7, y: 7, width: 86, height: 86), xRadius: 20, yRadius: 20)
        tile.addClip()
        NSGradient(colors: [ink(0x161143), ink(0x563db5), ink(0xf78abd)])!.draw(in: tile, angle: -79)
        let moon = NSBezierPath()
        moon.move(to: CGPoint(x: 50, y: 80))
        moon.curve(to: CGPoint(x: 57, y: 44), controlPoint1: CGPoint(x: 18, y: 77), controlPoint2: CGPoint(x: 18, y: 31))
        moon.curve(to: CGPoint(x: 66, y: 53), controlPoint1: CGPoint(x: 61.5, y: 45.5), controlPoint2: CGPoint(x: 65, y: 49))
        moon.curve(to: CGPoint(x: 50, y: 80), controlPoint1: CGPoint(x: 43, y: 47), controlPoint2: CGPoint(x: 37, y: 69))
        cg.setShadow(offset: .zero, blur: CGFloat(size)/14, color: ink(0xffb9ff).cgColor)
        NSGradient(colors: [ink(0xffcde8), ink(0xfff6de)])!.draw(in: moon, angle: 85)
        func star(_ x: CGFloat, _ y: CGFloat, _ r: CGFloat) {
            cg.saveGState()
            cg.translateBy(x: x, y: y)
            cg.scaleBy(x: r*0.84, y: r)
            cg.move(to: CGPoint(x:0,y:1))
            for (a,b) in [(1.0,0.0),(0,-1),(-1,0),(0,1)] {
                cg.addQuadCurve(to: CGPoint(x:a,y:b), control: CGPoint(x:(a-b)*0.12,y:(a+b)*0.12))
            }
            cg.setFillColor(NSColor.white.cgColor)
            cg.fillPath()
            cg.restoreGState()
        }
        star(62,69,12)
        if size >= 64 { star(76,57,3.1); star(25,73,2.5); star(74,79,1.6); star(18,53,1.5) }
        cg.setShadow(offset: .zero, blur: 0, color: nil)
        for (dy, left, right) in [(0.0,0x8a5cfe,0xffb6ee),(-9.0,0x3e27b6,0x956aff),(-20.0,0x100c44,0x4437aa)] {
            let wave = NSBezierPath()
            wave.move(to: CGPoint(x:4,y:32+dy))
            wave.curve(to: CGPoint(x:97,y:56+dy), controlPoint1: CGPoint(x:36,y:64+dy),
                       controlPoint2: CGPoint(x:56,y:14+dy))
            wave.line(to: CGPoint(x:97,y:0))
            wave.line(to: CGPoint(x:4,y:0))
            wave.close()
            NSGradient(starting:ink(left),ending:ink(right))!.draw(in:wave, angle:24)
            NSColor.white.withAlphaComponent(0.55).setStroke()
            wave.lineWidth = 0.55
            wave.stroke()
        }
        NSColor.white.withAlphaComponent(0.32).setStroke()
        tile.lineWidth = 1.4
        tile.stroke()
        NSGraphicsContext.restoreGraphicsState()
        let name = "icon_\(side)x\(side)" + (scale == 2 ? "@2x" : "") + ".png"
        try bitmap.representation(using: .png, properties: [:])!.write(to: directory.appendingPathComponent(name))
    }
}
