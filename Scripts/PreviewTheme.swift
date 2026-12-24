// Render an uninstalled theme locally. Only the menu labels and clock
// are simulated. The accent layers and the status mark come from Violet.
import AppKit
import AVFoundation
import CoreImage
import ImageIO
import Metal
import UniformTypeIdentifiers

private struct Failure: Error, CustomStringConvertible {
    let description: String
    init(_ message: String) { description = message }
}

private let rgb = CGColorSpace(name: CGColorSpace.sRGB)!

private func bitmap(width: Int, height: Int, draw: (CGContext) -> Void) throws -> CGImage {
    guard let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8,
                                  bytesPerRow: 0, space: rgb,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
    else { throw Failure("Could not create the drawing context.") }
    context.interpolationQuality = .high
    draw(context)
    guard let result = context.makeImage() else { throw Failure("Could not render image.") }
    return result
}

@MainActor
private final class MenuPreview {
    private let texture: MTLTexture
    private let clearFrame: Data
    private let renderer: CARenderer
    private let context: CIContext
    private let start: CFTimeInterval

    init(palette: BarPalette, art: BarArt) throws {
        let menu = CGRect(x: 0, y: art.drop, width: 1280, height: 31)
        let bounds = CGRect(x: 0, y: 0, width: menu.width, height: menu.maxY)
        let spec = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm,
                     width: Int(bounds.width), height: Int(bounds.height), mipmapped: false)
        spec.usage = [.renderTarget, .shaderRead, .shaderWrite]
        spec.storageMode = .shared
        guard let device = MTLCreateSystemDefaultDevice(), let output = device.makeTexture(descriptor: spec)
        else { throw Failure("Metal is required for the menu bar preview.") }
        texture = output
        clearFrame = Data(count: output.width * output.height * 4)
        context = CIContext(mtlDevice: device)
        renderer = CARenderer(mtlTexture: output, options: nil)

        let root = CALayer()
        root.frame = bounds
        let labels = CALayer()
        labels.frame = menu
        labels.contents = try Self.sampleMenu(width: Int(menu.width), height: Int(menu.height))
        root.addSublayer(labels)

        // This window is never ordered onto the screen. Reparent its layers
        // under CARenderer to sample animations at controlled times.
        let accent = AccentWindow(rect: menu)
        accent.configure(rect: menu, scale: 2, palette: palette, style: .glow, art: art, solidEdge: false)
        guard let layers = accent.contentView?.layer?.sublayers else { throw Failure("Missing accent layers.") }
        for layer in layers { root.addSublayer(layer) }
        renderer.bounds = bounds
        renderer.layer = root
        CATransaction.flush()
        start = CACurrentMediaTime()
    }

    private static func sampleMenu(width: Int, height: Int) throws -> CGImage {
        try bitmap(width: width, height: height) { cg in
            NSGraphicsContext.saveGraphicsState()
            defer { NSGraphicsContext.restoreGraphicsState() }
            NSGraphicsContext.current = NSGraphicsContext(cgContext: cg, flipped: false)
            cg.setFillColor(CGColor(gray: 0.065, alpha: 0.61))
            cg.fill(CGRect(x: 0, y: 0, width: width, height: height))
            func label(_ text: String, at x: CGFloat, bold: Bool = false) {
                (text as NSString).draw(at: CGPoint(x: x, y: 8), withAttributes: [
                    .font: NSFont.systemFont(ofSize: 13, weight: bold ? .bold : .medium),
                    .foregroundColor: NSColor.white
                ])
            }
            label("Desktop", at: 20, bold: true)
            label("File     Edit     View     Window     Help", at: 100)
            label("Mon Dec 21    7:42 PM", at: CGFloat(width - 155))
            let mark = CGRect(x: width - 190, y: 7, width: 19, height: 18)
            cg.beginTransparencyLayer(auxiliaryInfo: nil)
            StatusMark.image().draw(in: mark)
            cg.setBlendMode(.sourceIn)
            cg.setFillColor(CGColor(gray: 1, alpha: 1))
            cg.fill(mark)
            cg.endTransparencyLayer()
        }
    }

    func composite(_ wallpaper: CGImage, at seconds: Double, width: Int) throws -> CGImage {
        // Transparent ornaments must not accumulate on last frame's pixels.
        clearFrame.withUnsafeBytes {
            texture.replace(region: MTLRegionMake2D(0, 0, texture.width, texture.height),
                            mipmapLevel: 0, withBytes: $0.baseAddress!, bytesPerRow: texture.width * 4)
        }
        renderer.beginFrame(atTime: start + seconds, timeStamp: nil)
        renderer.addUpdate(renderer.bounds)
        renderer.render()
        renderer.endFrame()
        guard let source = CIImage(mtlTexture: texture, options: [.colorSpace: rgb]),
              let bar = context.createCGImage(source, from: source.extent)
        else { throw Failure("Could not render menu animation.") }
        let height = width * 9 / 16
        return try bitmap(width: width, height: height) { cg in
            let w = CGFloat(width), h = CGFloat(height)
            let scale = max(w / CGFloat(wallpaper.width), h / CGFloat(wallpaper.height))
            let sw = CGFloat(wallpaper.width) * scale, sh = CGFloat(wallpaper.height) * scale
            cg.draw(wallpaper, in: CGRect(x: (w - sw) / 2, y: (h - sh) / 2, width: sw, height: sh))
            let menuHeight = w * CGFloat(bar.height) / CGFloat(bar.width)
            cg.draw(bar, in: CGRect(x: 0, y: h - menuHeight, width: w, height: menuHeight))
        }
    }
}

@main @MainActor
struct PreviewTheme {
    static func main() async {
        do {
            let args = CommandLine.arguments
            guard args.count == 3 else { throw Failure("Usage: preview-theme PATH.violettheme OUTPUT_NEW_DIRECTORY") }
            let theme = try Background.read(URL(filePath: args[1], directoryHint: .isDirectory))
            let target = URL(filePath: args[2], directoryHint: .isDirectory).standardizedFileURL
            let fm = FileManager.default
            guard !fm.fileExists(atPath: target.path) else { throw Failure("Output directory already exists.") }
            let scratch = target.deletingLastPathComponent().appending(path: ".preview-\(UUID())")
            try fm.createDirectory(at: scratch, withIntermediateDirectories: true)
            defer { try? fm.removeItem(at: scratch) }
            NSApplication.shared.setActivationPolicy(.prohibited)
            try await render(theme, to: scratch)
            try fm.moveItem(at: scratch, to: target)
            print("\(theme.info.name) · \(theme.info.art.title) → \(target.path)")
        } catch {
            FileHandle.standardError.write(Data("preview-theme: \(error)\n".utf8))
            exit(1)
        }
    }

    private static func render(_ theme: Background, to folder: URL) async throws {
        let asset = try await Movie.validate(theme.url)
        guard let track = try await asset.loadTracks(withMediaType: .video).first else { throw Failure("No video.") }
        let range = try await track.load(.timeRange)
        let generator = AVAssetImageGenerator(asset: asset)
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(width: 1920, height: 1920)
        generator.requestedTimeToleranceBefore = .zero
        generator.requestedTimeToleranceAfter = .zero
        let first = try await generator.image(at: range.start).image
        let middle = try await generator.image(at: range.start + CMTimeMultiplyByFloat64(range.duration, multiplier: 0.5)).image
        let last = try await generator.image(at: range.end - CMTime(value: 1, timescale: range.end.timescale)).image

        func save(_ image: CGImage, _ name: String) throws {
            let url = folder.appending(path: name + ".png")
            guard let file = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil)
            else { throw Failure("Could not open \(name).png.") }
            CGImageDestinationAddImage(file, image, nil)
            guard CGImageDestinationFinalize(file) else { throw Failure("Could not write \(name).png.") }
        }
        try save(first, "first")
        try save(middle, "middle")
        try save(last, "last")
        let seam = try bitmap(width: first.width * 2, height: first.height) { cg in
            cg.draw(last, in: CGRect(x: 0, y: 0, width: first.width, height: first.height))
            cg.draw(first, in: CGRect(x: first.width, y: 0, width: first.width, height: first.height))
        }
        try save(seam, "seam")

        let palette: BarPalette
        if let colors = theme.info.palette { palette = colors } else { palette = await BarPalette.sample(asset) }
        let preview = try MenuPreview(palette: palette, art: theme.info.art)
        let desktop = try preview.composite(middle, at: 0, width: 1280)
        try save(desktop, "desktop")
        guard let bar = desktop.cropping(to: CGRect(x: 0, y: 0, width: desktop.width, height: 72))
        else { throw Failure("Could not crop menu sample.") }
        try save(bar, "bar")

        // The midpoint crosses from the end of the clip to its first frame.
        let count = 40, step = 0.1
        let url = folder.appending(path: "preview.gif")
        guard let file = CGImageDestinationCreateWithURL(url as CFURL, UTType.gif.identifier as CFString, count, nil)
        else { throw Failure("Could not open preview.gif.") }
        CGImageDestinationSetProperties(file, [kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFLoopCount: 0]] as CFDictionary)
        let properties = [kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFDelayTime: step]] as CFDictionary
        generator.maximumSize = CGSize(width: 960, height: 960)
        for i in 0..<count {
            let offset = (Double(i - count / 2) * step).truncatingRemainder(dividingBy: range.duration.seconds)
            let relative = CMTime(seconds: offset, preferredTimescale: 60000)
            let time = relative < .zero ? range.end + relative : range.start + relative
            let frame = try await generator.image(at: time).image
            try autoreleasepool {
                let image = try preview.composite(frame, at: Double(i + 1) * step, width: 640)
                CGImageDestinationAddImage(file, image, properties)
            }
        }
        guard CGImageDestinationFinalize(file) else { throw Failure("Could not write preview.gif.") }
    }
}
