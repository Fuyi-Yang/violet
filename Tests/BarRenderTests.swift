import AppKit

/// Offscreen pixel checks. The NSWindow is never ordered onto the desktop.
@main
struct BarRenderTests {
    // Fixed colors keep the pixel checks independent of video decoding.
    static let violet = BarPalette(
        left: CGColor(srgbRed: 117/255, green: 77/255, blue: 1, alpha: 1),
        center: CGColor(srgbRed: 1, green: 78/255, blue: 240/255, alpha: 1),
        right: CGColor(srgbRed: 162/255, green: 68/255, blue: 1, alpha: 1)
    )

    // Premultiplied sRGB source-over. The accent affects the foreground glyphs too.
    static func luminance(_ color: SIMD3<Double>) -> Double {
        func linear(_ c: Double) -> Double {
            c <= 0.04045 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4)
        }
        return 0.2126 * linear(color.x) + 0.7152 * linear(color.y) + 0.0722 * linear(color.z)
    }

    @MainActor
    static func test(_ window: AccentWindow, scale: Int, style: BarStyle, solid: Bool) -> Bool {
        let rect = CGRect(x: 0, y: 100, width: scale == 1 ? 1920 : 1512, height: 31)
        let line = style == .line
        window.configure(rect: rect, scale: CGFloat(scale), palette: violet, style: style, solidEdge: solid)
        if style == .glow { window.highlight(at: 160) }
        let decorated = style == .glow || style == .still
        let expected = decorated ? rect.union(rect.offsetBy(dx: 0, dy: -16)) : rect
        let layer = window.contentView!.layer!
        let width = Int(expected.width) * scale, height = Int(expected.height) * scale
        let flags = CGBitmapInfo.byteOrder32Big.rawValue | CGImageAlphaInfo.premultipliedLast.rawValue
        let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8,
                                bytesPerRow: width * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                bitmapInfo: flags)!
        defer { withExtendedLifetime(context) {} }
        context.scaleBy(x: CGFloat(scale), y: CGFloat(scale))
        layer.render(in: context)
        let pixels = context.data!.assumingMemoryBound(to: UInt8.self)
        var failures = [String]()
        if window.barFrame != rect || window.frame != expected || layer.bounds.size != expected.size {
            failures.append("geometry")
        }
        if !line {
            // Average across the strip so isolated stars don't skew the edge profile.
            let profile = (0..<(6 * scale)).map { row -> Double in
                let start = (31 * scale - 1 - row) * width * 4
                var sum = 0
                for x in 0..<width { sum += Int(pixels[start + x * 4 + 3]) }
                return Double(sum) / Double(width * 255)
            }
            let steps = zip(profile, profile.dropFirst()).map { $0 - $1 }
            if profile.first! < 0.9 || profile.last! > 0.65 ||
                steps.max()! > 0.26 / Double(scale) || steps.min()! < -0.02 {
                failures.append("upper edge fade \(profile)")
            }
        }
        var dark = 0, light = 0, text = 0, tinted = 0, seam = 0, detail = 0
        var clear = 0
        var depths = [Int](repeating: 0, count: width)
        // The bitmap stores the top row first, followed by the bar and the hanging artwork.
        for y in 0..<height {
            for x in 0..<width {
                let i = (y * width + x) * 4
                let alpha = Double(pixels[i + 3]) / 255
                if y >= 31 * scale {
                    if alpha <= 0.02 { clear += 1 }
                    if alpha >= 0.15 {
                        detail += 1
                        depths[x] = (y - 31 * scale) / scale + 1
                    }
                } else if y >= 30 * scale {
                    if alpha > 0.45 { seam += 1 }
                } else {
                    let rgb = SIMD3<Double>(Double(pixels[i]), Double(pixels[i + 1]), Double(pixels[i + 2])) / 255
                    if line {
                        if alpha > 0 { tinted += 1 }
                    } else if alpha >= 0.15 && rgb.max() - rgb.min() > 0.03 {
                        tinted += 1
                    }
                    guard y >= 6 * scale && y < 25 * scale else { continue }
                    text += 1
                    let white = luminance(rgb + (1 - alpha))
                    let black = luminance(rgb)
                    let dim = luminance(rgb + SIMD3<Double>(25, 25, 28) * ((1 - alpha) / 255))
                    let bright = luminance(rgb + SIMD3<Double>(237, 237, 240) * ((1 - alpha) / 255))
                    if (white + 0.05) / (dim + 0.05) >= 4.5 { dark += 1 }
                    if (bright + 0.05) / (black + 0.05) >= 4.5 { light += 1 }
                }
            }
        }
        func percent(_ count: Int, _ total: Int) -> Double { 100 * Double(count) / Double(total) }
        let wash = percent(tinted, width * 30 * scale)
        let ornament = percent(detail, width * 16 * scale)
        let transparent = percent(clear, width * 16 * scale)
        let levels = Set(depths).count
        if line ? tinted != 0 : wash < 90 { failures.append("tint") }
        if percent(seam, width * scale) < 90 { failures.append("seam") }
        if percent(dark, text) < 90 || percent(light, text) < 90 { failures.append("contrast") }
        if decorated && (ornament < 0.5 || transparent < 20 || levels < 5 || depths.max()! < 6) {
            failures.append("detail")
        }
        print("\(style) \(scale)x solid=\(solid)",
              String(format: "tint %.1f%% contrast dark/light %.1f%%/%.1f%% detail %.1f%% clear %.1f%%",
                     wash, percent(dark, text), percent(light, text), ornament, transparent),
              "depths \(levels)", failures.isEmpty ? "PASS" : "FAIL \(failures)")
        return failures.isEmpty
    }

    @MainActor static func spacing(width: CGFloat) -> Bool {
        func artwork(_ animated: Bool) -> [CALayer] {
            let canvas = CALayer()
            canvas.bounds = CGRect(x: 0, y: 0, width: width, height: 47)
            Starlight.populate(canvas, scale: 1, palette: violet, animated: animated)
            return canvas.sublayers!.first!.sublayers!.filter {
                $0.name != "ribbon" && $0.name != "meteor"
            }.sorted { $0.position.x < $1.position.x }
        }
        let layers = artwork(true)
        let fixed = artwork(false)
        guard layers.count == fixed.count, zip(layers, fixed).allSatisfy({
            $0.name == $1.name && $0.position == $1.position
        }) else { return false }

        let pieces = layers.filter { $0.name != "freeStar" }
        let stars = layers.filter { $0.name == "freeStar" }
        guard pieces.count == 11, stars.count > 2 else { return false }
        var end: CGFloat = 0
        for piece in pieces {
            let radius: CGFloat = switch piece.name {
            case "dipper", "constellation": 22
            case "crescent": 10
            case "blossom": 19
            case "prism": 33
            default: max(13, piece.bounds.width / 2)
            }
            let x = piece.position.x
            guard x - radius >= end, x + radius <= width else { return false }
            end = x + radius
            let clearance = piece.name == "prism" ? 16 : (piece.bounds.isEmpty ? radius : 13)
            if stars.contains(where: { abs($0.position.x - x) < clearance }) { return false }
        }
        let gaps = zip(pieces, pieces.dropFirst()).map { Int($1.position.x - $0.position.x) }
        let starGaps = zip(stars, stars.dropFirst()).map { $1.position.x - $0.position.x }
        let valid = gaps.max()! > gaps.min()! * 2 && starGaps.min()! >= 9
        print("Spacing", width, "points", gaps, "stars", stars.count, valid ? "PASS" : "FAIL")
        return valid
    }

    private static func dragonPass(_ layers: [CALayer], expected: Bool) -> Bool {
        let swimmers = layers.filter { $0.name == "waterDragon" }
        let tides = layers.filter { $0.name == "dragonTide" }
        if !expected {
            return swimmers.isEmpty && tides.isEmpty && layers.allSatisfy { $0.animation(forKey: "dragonPass") == nil }
        }
        guard swimmers.count == 1, tides.count == 1, let dragon = swimmers.first,
              let canvas = dragon.superlayer,
              let water = tides.first as? CAGradientLayer, water.bounds.width == canvas.bounds.width,
              water.locations == BarPalette.tintLocations, water.colors as? [CGColor] == violet.tintColors,
              let mask = water.mask, mask.name == "dragonWake", let contents = mask.contents,
              CFGetTypeID(contents as CFTypeRef) == CGImage.typeID,
              let pass = dragon.animation(forKey: "dragonPass") as? CAAnimationGroup,
              let glide = pass.animations?.first as? CAKeyframeAnimation,
              let points = (glide.values as? [NSValue])?.map({ $0.pointValue }),
              let start = points.first, let end = points.last,
              start.x < -dragon.bounds.width/2, end.x > canvas.bounds.width + dragon.bounds.width/2,
              zip(points, points.dropFirst()).allSatisfy({ $0.x < $1.x }),
              points.allSatisfy({ min($0.y, canvas.bounds.height - $0.y) >= dragon.bounds.height/2 }),
              glide.beginTime + glide.duration < pass.duration, pass.repeatCount.isInfinite,
              let swim = pass.animations?.compactMap({ $0 as? CAKeyframeAnimation }).first(where: { $0.keyPath == "contents" }),
              let poses = swim.values as? [CGImage], poses.count >= 45,
              swim.repeatDuration == glide.duration,
              let wake = mask.animation(forKey: "dragonPass") as? CAAnimationGroup,
              wake.duration == pass.duration, wake.animations?.first?.duration == glide.duration else { return false }

        let velocity = (end.x - start.x) / glide.duration
        guard velocity <= 83, dragon.bounds.width > 5.4 * dragon.bounds.height,
              mask.bounds.width > 1.6 * dragon.bounds.width else { return false }
        let names = ["moonDial", "waterLotus", "jadeDrop", "pearlArc", "mist"]
        let parts = layers.filter { names.contains($0.name ?? "") }.sorted { $0.position.x < $1.position.x }
        var previous = 0.0
        for part in parts {
            guard let group = part.animation(forKey: "dragonPass") as? CAAnimationGroup,
                  group.duration == pass.duration,
                  let dip = group.animations?.first as? CAKeyframeAnimation,
                  dip.isAdditive, dip.keyPath == "position.y", dip.beginTime >= previous,
                  dip.duration > 3, dip.beginTime + dip.duration < pass.duration,
                  abs(dip.beginTime + dip.duration/2 - glide.beginTime - (part.position.x-start.x)/velocity) < 0.001,
                  let offsets = dip.values as? [NSNumber], offsets.first == 0, offsets.last == 0,
                  offsets.count > 2, offsets[offsets.count/2].doubleValue < -3,
                  offsets.elementsEqual(offsets.reversed(), by: { abs($0.doubleValue - $1.doubleValue) < 0.0001 }),
                  zip(offsets, offsets.dropFirst()).prefix(offsets.count/2).allSatisfy({ $0.doubleValue >= $1.doubleValue })
            else { return false }
            previous = dip.beginTime
        }
        return !parts.isEmpty && layers.contains { $0.name == "wakeThread" }
    }

    @MainActor static func main() {
        NSApplication.shared.setActivationPolicy(.accessory)
        let window = AccentWindow(rect: CGRect(x: 0, y: 100, width: 1920, height: 31))
        var success = true
        func tree(_ parent: CALayer) -> [CALayer] {
            [parent] + (parent.sublayers ?? []).flatMap(tree)
        }
        for art in BarArt.allCases {
            var valid = true
            for (width, height) in [(800, 24), (1512, 34), (1920, 31), (3440, 31)] {
                let frame = CGRect(x: 0, y: 100, width: width, height: height)
                for style in [BarStyle.glow, .still] {
                    window.configure(rect: frame, scale: 2, palette: violet, style: style, art: art, solidEdge: false)
                    let layers = tree(window.contentView!.layer!)
                    guard let root = layers.first(where: { $0.name == "art." + art.rawValue }) else {
                        valid = false
                        continue
                    }
                    window.adjust(opacity: 0.4, speed: 0.75)
                    let now = CACurrentMediaTime()
                    let delta = root.convertTime(now + 1, from: nil) - root.convertTime(now, from: nil)
                    valid = valid && abs(delta - 0.75) < 0.001 && abs(window.alphaValue - 0.4) < 0.01
                    window.adjust(opacity: 1, speed: 1)
                    valid = valid && root.speed == 1 && window.alphaValue == 1
                    let moving = tree(root).contains { !($0.animationKeys() ?? []).isEmpty }
                    valid = valid && moving == (style == .glow) && window.frame.height == frame.height + art.drop
                    valid = valid && dragonPass(layers, expected: art == .lotus && style == .glow)
                    if art != .starlight {
                        valid = valid && !layers.contains { $0.name == "meteor" }
                    }
                }
            }
            print("Animated and still artwork", art.rawValue, valid ? "PASS" : "FAIL")
            success = success && valid
        }
        for width: CGFloat in [640, 800, 1090, 1280, 1512, 1920, 2560, 3440] {
            if !spacing(width: width) { success = false }
        }
        for scale in [1, 2] {
            for solid in [false, true] {
                for style in [BarStyle.still, .glow, .tint, .line] {
                    if !test(window, scale: scale, style: style, solid: solid) { success = false }
                }
            }
        }
        window.close()
        if !success { exit(1) }
    }
}
