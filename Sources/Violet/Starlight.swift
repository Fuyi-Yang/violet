import AppKit

/// Rasterize each strand and its jewels once. Core Animation composites the
/// independent transforms. No display link or frame-by-frame path rebuilding.
enum Starlight {
    static let drop: CGFloat = 16

    private enum Hanger: String, CaseIterable {
        case pendulum, bell, elastic
    }

    private struct Sky {
        var seed: UInt64 = 0x66A8F2
        mutating func next(_ min: CGFloat, _ max: CGFloat) -> CGFloat {
            seed = seed &* 6364136223846793005 &+ 1442695040888963407
            return min + (max - min) * CGFloat(seed >> 32) / CGFloat(UInt32.max)
        }

        // Reserve each object's full motion first, then divide the leftover space
        // into unequal gaps. Squared weights give us both clusters and open areas.
        mutating func centers(in width: CGFloat, radii: [CGFloat], padding: CGFloat) -> [CGFloat] {
            guard !radii.isEmpty else { return [] }
            let weights = (0...radii.count).map { _ -> CGFloat in
                let n = next(0, 1)
                return 0.04 + n * n
            }
            let free = width - 2 * radii.reduce(0, +)
            guard free >= 0 else { return [] }
            let minimum = min(padding, free / CGFloat(weights.count))
            let unit = (free - minimum * CGFloat(weights.count)) / weights.reduce(0, +)
            var edge: CGFloat = 0
            return zip(radii, weights).map { radius, weight in
                let x = edge + minimum + weight * unit + radius
                edge = x + radius
                return x.rounded()
            }
        }
    }

    static func populate(_ parent: CALayer, scale: CGFloat, palette: BarPalette, animated: Bool) {
        let size = parent.bounds.size
        let space = CGColorSpace(name: CGColorSpace.sRGB)!
        let field = CALayer()
        field.bounds = parent.bounds.offsetBy(dx: 0, dy: -drop)
        field.position = CGPoint(x: size.width / 2, y: size.height / 2)
        parent.addSublayer(field)

        func bitmap(_ rect: CGRect) -> CGContext {
            let ctx = CGContext(data: nil, width: Int(rect.width * scale), height: Int(rect.height * scale),
                                bitsPerComponent: 8, bytesPerRow: 0, space: space,
                                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
            ctx.scaleBy(x: scale, y: scale)
            ctx.translateBy(x: -rect.minX, y: -rect.minY)
            ctx.setLineCap(.round)
            ctx.setLineJoin(.round)
            return ctx
        }
        let background = bitmap(field.bounds)
        var c = background
        var sky = Sky()
        var motion = Sky(seed: 0xF175)
        // Keep the same coordinates inside every tile, with y=0 at the seam.
        // Scale about the baseline so the ends of the strands stay anchored.
        func tile(_ rect: CGRect, in owner: CALayer, axis: CGFloat, draw: () -> Void) -> CALayer {
            let previous = c
            c = bitmap(rect)
            defer { c = previous }
            draw()
            let part = CALayer()
            part.contentsScale = scale
            part.bounds = rect
            part.anchorPoint = CGPoint(x: 0.5, y: (axis - rect.minY) / rect.height)
            part.position = CGPoint(x: rect.midX, y: axis)
            part.contents = c.makeImage()
            owner.addSublayer(part)
            return part
        }

        func cycle(_ part: CALayer, _ key: String, seconds: Double, phase: Double? = nil, values: [Any]) {
            let animation = CAKeyframeAnimation(keyPath: key)
            animation.values = values
            animation.duration = seconds
            animation.timeOffset = phase ?? motion.next(0, seconds)
            animation.repeatCount = .infinity
            animation.preferredFrameRateRange = CAFrameRateRange(minimum: 15, maximum: 30, preferred: 24)
            part.add(animation, forKey: key)
        }

        let sine = (0...64).map { sin(2 * CGFloat.pi * CGFloat($0) / 64) }
        // Keep the 1.4 timing independent of any changes to the hanging ornaments.
        func sway(_ part: CALayer, index: Int, span: CGFloat) {
            guard animated else { return }
            let first = index == 0
            let origin = part.position.x
            let distance = span * (first ? 0.11 : 0.15)
            let low: CGFloat = 0.64
            let high: CGFloat = first ? 1.14 : 1.0
            let midpoint = (high + low) / 2
            let amplitude = (high - low) / 2
            let scales = sine.map { midpoint + $0 * amplitude }
            cycle(part, "position.x", seconds: first ? 10.2223 : 8.8894, phase: first ? 2.3504 : 5.5799,
                  values: sine.map { origin + $0 * distance })
            cycle(part, "transform.scale.y", seconds: first ? 7.7814 : 6.6538, phase: first ? 4.3297 : 3.8723,
                  values: scales)
        }

        func ride(_ strand: CALayer, at start: CGFloat, seconds: Double,
                  point: (CGFloat) -> CGPoint, draw: (CGPoint) -> Void) {
            let origin = point(start)
            let rect = CGRect(x: origin.x - 15, y: origin.y - 8, width: 30, height: 16)
            let jewel = tile(rect, in: strand, axis: origin.y) { draw(origin) }
            jewel.name = "traveler"
            guard animated else { return }
            // Sample the very same points as the stroke, in increasing x order.
            // Travel speed exceeds the largest backward velocity of the parent.
            let phase = seconds * (start + 1) / 2
            let path = (-120...120).map { NSValue(point: point(CGFloat($0) / 120)) }
            cycle(jewel, "position", seconds: seconds, phase: phase, values: path)
            // Zero at both ends hides the wrap, even on slow refresh displays.
            let light: [Double] = (0...100).map { step in
                let ramp = min(1, Double(min(step, 100 - step)) / 4)
                return ramp * (0.84 + 0.16 * sin(Double(step) * 0.27 + start * 5))
            }
            cycle(jewel, "opacity", seconds: seconds, phase: phase, values: light)
        }

        let width = size.width
        let height = size.height - drop
        let ice = CGColor(srgbRed: 0.78, green: 0.88, blue: 1, alpha: 1)
        let rose = NSColor(cgColor: palette.center)!.blended(withFraction: 0.52, of: .white)!.cgColor
        let lilac = NSColor(cgColor: palette.left)!.blended(withFraction: 0.62, of: .white)!.cgColor

        func dot(_ x: CGFloat, _ y: CGFloat, _ r: CGFloat, _ color: CGColor, _ alpha: CGFloat) {
            c.setFillColor(color.copy(alpha: alpha)!)
            c.fillEllipse(in: CGRect(x: x - r, y: y - r, width: r * 2, height: r * 2))
        }

        func haze(_ x: CGFloat, _ y: CGFloat, _ rx: CGFloat, _ ry: CGFloat, _ color: CGColor, _ strength: CGFloat) {
            let gradient = CGGradient(colorsSpace: space, colors: [color.copy(alpha: strength)!,
                color.copy(alpha: strength * 0.32)!, color.copy(alpha: 0)!] as CFArray,
                locations: [0, 0.39, 1])!
            c.saveGState()
            c.translateBy(x: x, y: y)
            c.scaleBy(x: rx, y: ry)
            c.drawRadialGradient(gradient, startCenter: .zero, startRadius: 0, endCenter: .zero, endRadius: 1, options: [])
            c.restoreGState()
        }

        func star(_ x: CGFloat, _ y: CGFloat, _ r: CGFloat, _ color: CGColor, _ alpha: CGFloat) {
            c.saveGState()
            c.translateBy(x: x, y: y)
            c.scaleBy(x: r * 0.78, y: r)
            c.setFillColor(color.copy(alpha: alpha)!)
            c.move(to: CGPoint(x: 0, y: 1))
            for _ in 0..<4 {
                c.addCurve(to: CGPoint(x: 1, y: 0), control1: CGPoint(x: 0.12, y: 0.18),
                           control2: CGPoint(x: 0.16, y: 0.10))
                c.rotate(by: -.pi/2)
            }
            c.fillPath()
            c.restoreGState()
        }

        func crystal(_ x: CGFloat, _ y: CGFloat, _ r: CGFloat, angle: CGFloat, ink: CGColor) {
            c.saveGState()
            c.translateBy(x: x, y: y)
            c.rotate(by: angle)
            c.setStrokeColor(ink)
            c.setLineWidth(0.85)
            for _ in 0..<6 {
                c.move(to: .zero)
                c.addLine(to: CGPoint(x: 0, y: r))
                c.move(to: CGPoint(x: -0.27 * r, y: 0.80 * r))
                c.addLine(to: CGPoint(x: 0, y: 0.54 * r))
                c.addLine(to: CGPoint(x: 0.27 * r, y: 0.80 * r))
                c.rotate(by: .pi / 3)
            }
            c.strokePath()
            c.restoreGState()
            dot(x, y, 1.15, .white, 1)
        }

        // Fine dust along the two edges. Keep the menu text band quiet.
        for _ in 0..<Int(width / 4.2) {
            let x = sky.next(0, width)
            let v = sky.next(0, 1)
            let y = sky.next(0, 1) < 0.48 ? height - v * v * 8 : v * v * 6 + 1
            dot(x, y, sky.next(0.32, 0.95), sky.next(0, 1) < 0.55 ? ice : rose, sky.next(0.18, 0.84))
        }
        // Keep the pendant order, but space all eleven pieces independently.
        let bell = max(6, round((width - 86) / 24))
        let elastic = max(6, round((width - 86) / 25))
        let hangers: [(kind: Hanger, radius: CGFloat, depth: CGFloat)] = [
            (.bell, min(bell, 76), 9.6), (.pendulum, 9, 11.1), (.elastic, min(elastic, 27), 10.6),
            (.bell, min(bell, 42), 6.2), (.pendulum, 9, 8), (.elastic, min(elastic, 51), 7.3)
        ]
        let charms: [(motif: Celestial.Motif, clearance: CGFloat)] = [
            (.crescent, 10), (.constellation, 22), (.blossom, 19), (.prism, 16), (.dipper, 22)
        ]
        var layout = Sky(seed: 708)
        var radii: [CGFloat] = []
        for (index, hanger) in hangers.enumerated() {
            if index > 0 {
                let charm = charms[index - 1]
                radii.append(charm.motif == .prism ? 33 : charm.clearance)
            }
            radii.append(max(13, hanger.radius))
        }
        let centers = layout.centers(in: width, radii: radii, padding: min(14, width / 80))
        var reserved: [ClosedRange<CGFloat>] = []
        var cords: [ClosedRange<CGFloat>] = []
        for (index, hanger) in hangers.enumerated() {
            guard !centers.isEmpty else { break }
            let (kind, radius, depth) = hanger
            let x = centers[index * 2]
            if index > 0 {
                let cx = centers[index * 2 - 1]
                let (motif, clearance) = charms[index - 1]
                reserved.append((cx - clearance)...(cx + clearance))
                if motif == .prism { cords.append((cx - 33)...(cx + 33)) }
                if !motif.floats {
                    let previousRight = centers[index * 2 - 2] + hangers[index - 1].radius
                    let room = min(cx - previousRight, x - radius - cx)
                    haze(cx, 0, min(44, room * 0.56), 10, palette.left, 0.28)
                }
                Celestial.decorate(motif, at: cx, on: field, scale: scale, animated: animated,
                                   ink: index.isMultiple(of: 2) ? rose : lilac, hue: palette.center,
                                   phase: CGFloat(index) * 1.13)
            }
            reserved.append((x - 13)...(x + 13))
            if kind != .pendulum { cords.append((x - radius)...(x + radius)) }
            let ink = sky.next(0, 1) < 0.5 ? rose : lilac
            let hue = sky.next(0, 1) < 0.6 ? palette.center : palette.left
            let base: CGFloat = 0.5
            let y = base - depth
            let extent = CGRect(x: x - radius, y: -drop, width: 2 * radius, height: drop + 2)
            haze(x, 0, max(24, radius), 10, hue, 0.39)

            // Local origin at the top pin. Only the pendulum rotates as a whole.
            let mount = CALayer()
            mount.name = kind.rawValue
            mount.bounds = extent
            mount.anchorPoint = CGPoint(x: 0.5, y: (base - extent.minY) / extent.height)
            mount.position = CGPoint(x: x, y: base)
            field.addSublayer(mount)
            // The base glyph is always fully visible. Only a white copy and
            // its halo pulse, sharing the exact same outline and attachment.
            let snow = index.isMultiple(of: 2)
            let angle = sky.next(0, 0.65)
            let size = min(snow ? 6.0 : 6.6, drop + y - 0.6)
            let rect = CGRect(x: x - 12, y: y - 8, width: 24, height: 16)
            func glyph(_ color: CGColor) {
                if snow {
                    crystal(x, y, size, angle: angle, ink: color)
                } else {
                    star(x, y, size, color, 1)
                    star(x, y, size * 0.53, .white, 1)
                }
            }
            let jewel = tile(rect, in: mount, axis: y) {
                haze(x, y, 10, 7, hue, 0.48)
                glyph(snow ? rose : ink)
            }
            jewel.name = snow ? "snowflake" : "star"
            if animated {
                let flash = tile(rect, in: jewel, axis: y) {
                    haze(x, y, 12, 8, .white, 0.46)
                    glyph(.white)
                }
                flash.name = "flash"
                flash.opacity = 0
                let intensity = (0...72).map { step -> Double in
                    let t = Double(step) / 72
                    return exp(-pow((t - 0.5) / 0.078, 2))
                }
                cycle(flash, "opacity", seconds: motion.next(3.3, 5.8), values: intensity)
            }
            switch kind {
            case .pendulum:
                dot(x, base, 1.2, ice, 0.95)
                let thread = tile(extent, in: mount, axis: base) {
                    c.setStrokeColor(ink.copy(alpha: 0.85)!)
                    c.setLineWidth(0.88)
                    c.move(to: CGPoint(x: x, y: base))
                    c.addLine(to: CGPoint(x: x, y: y))
                    c.strokePath()
                    dot(x, base - depth * 0.4, 0.9, ice, 0.88)
                }
                thread.zPosition = -1
                if animated {
                    let angle = motion.next(0.20, 0.43)
                    let period = motion.next(4.3, 5.9) * sqrt(depth / 9)
                    cycle(mount, "transform.rotation.z", seconds: period, values: sine.map { angle * $0 })
                }
            case .bell:
                // Stretch the two halves in opposition around their fixed outer
                // ends. Their shared minimum and the jewel follow the same phase.
                let spread: CGFloat = index == 0 ? 6.4 : 9.8
                let shift = min(3.2, radius * 0.058)
                let period = motion.next(6.8, 11.5)
                let phase = motion.next(0, period)
                for side: CGFloat in [-1, 1] {
                    let pin = x + side * radius
                    let rect = CGRect(x: min(x, pin), y: -12, width: radius, height: 14)
                    let half = tile(rect, in: mount, axis: base) {
                        c.setStrokeColor(ink.copy(alpha: 0.94)!)
                        c.setLineWidth(0.90)
                        c.move(to: CGPoint(x: x, y: y))
                        for j in 1...44 {
                            let t = CGFloat(j) / 44
                            let falloff = (exp(-spread * t * t) - exp(-spread)) / (1 - exp(-spread))
                            c.addLine(to: CGPoint(x: x + side * radius * t, y: base - depth * falloff))
                        }
                        c.strokePath()
                    }
                    half.anchorPoint.x = side < 0 ? 0 : 1
                    half.position.x = pin
                    half.zPosition = -1
                    if animated {
                        cycle(half, "transform.scale.x", seconds: period, phase: phase,
                              values: sine.map { 1 - side * shift * $0 / radius })
                    }
                }
                if animated {
                    cycle(jewel, "position.x", seconds: period, phase: phase,
                          values: sine.map { x + shift * $0 })
                }
            case .elastic:
                // A loaded cord has two taut segments and a tiny rounded seat.
                // Bake it into the background so only the suspended jewel blinks.
                c.setStrokeColor(ink.copy(alpha: 0.89)!)
                c.setLineWidth(0.84)
                c.move(to: CGPoint(x: x - radius, y: base))
                c.addLine(to: CGPoint(x: x - 1, y: y + depth / radius))
                c.addQuadCurve(to: CGPoint(x: x + 1, y: y + depth / radius), control: CGPoint(x: x, y: y))
                c.addLine(to: CGPoint(x: x + radius, y: base))
                c.strokePath()
                for side: CGFloat in [-1, 1] {
                    dot(x + side * radius, base, 1.1, ice, 0.98)
                }
            }
        }
        // Scatter stars in the free space below the seam. A separate seed keeps
        // this layout stable without shifting the ribbons or the hanging jewels.
        var scatter = Sky(seed: 0xA57E)
        var period = 0.0
        var phase = 0.0
        var starIndex = 0
        var start: CGFloat = 4
        for exclusion in reserved + [(width - 4)...width] {
            let gap = exclusion.lowerBound - start
            let count = max(0, Int((gap / 18.5).rounded()))
            let sizes = [CGFloat](repeating: 4.5, count: count)
            for offset in layout.centers(in: gap, radii: sizes, padding: 0) {
                let x = start + offset
                let r = scatter.next(0, 1) < 0.62 ? scatter.next(2.25, 3.45) : scatter.next(3.6, 4.7)
                let top = cords.contains { $0.contains(x) } ? 6.0 : 0.6
                let y = -round(scatter.next(top + r, drop - r - 0.5))
                let pink = scatter.next(0, 1) < 0.48
                let tint = pink ? rose : lilac
                let rect = CGRect(x: x - 7, y: y - 7, width: 14, height: 14)
                let spark = tile(rect, in: field, axis: y) {
                    haze(x, y, r * 1.52, r * 1.46, pink ? palette.center : palette.left, 0.3)
                    star(x, y, r, tint, 1)
                    dot(x, y, r * 0.22, .white, 0.9)
                }
                spark.name = "freeStar"
                let peak = scatter.next(0.83, 1)
                spark.opacity = Float(peak * 0.82)
                // Neighboring trios share a period but fade a third of a cycle apart.
                if starIndex.isMultiple(of: 3) {
                    period = scatter.next(8, 15)
                    phase = scatter.next(0, period)
                }
                starIndex += 1
                phase = (phase + period / 3).truncatingRemainder(dividingBy: period)
                if animated {
                    cycle(spark, "opacity", seconds: period, phase: phase,
                          values: [0, 0.16, 0.52, 0.84, 0.98, 1, 0.98, 0.84, 0.52, 0.16, 0].map { $0 * peak })
                }
            }
            start = max(start, exclusion.upperBound)
        }

        // A pair of wisps with dust in the middle of the bar. Fade the ends so
        // longer application menus can cross them without a hard boundary.
        let mid = width * 0.46
        let span = min(0.235 * width, 480, max(50, mid - 380))
        haze(mid - span * 0.53, height * 0.73, span * 0.55, 23, palette.left, 0.15)
        haze(mid + span * 0.28, height * 0.28, span * 0.64, 19, palette.center, 0.14)
        func wave(_ t: CGFloat) -> CGFloat {
            height * (0.50 + 0.23 * sin(6 * t) - 0.11 * cos(13 * t))
        }
        for i in 0..<2 {
            func ribbonPoint(_ t: CGFloat) -> CGPoint {
                CGPoint(x: mid + span * t, y: wave(t) + CGFloat(i) * (5 * sin(4 * t) - 2))
            }
            let rect = CGRect(x: mid - ceil(span), y: -3, width: 2 * ceil(span), height: height + 6)
            let strand = tile(rect, in: field, axis: height / 2) {
                for index in -120...120 {
                    let point = ribbonPoint(CGFloat(index) / 120)
                    if index == -120 { c.move(to: point) } else { c.addLine(to: point) }
                }
                c.setLineWidth(i == 0 ? 0.95 : 0.72)
                c.replacePathWithStrokedPath()
                c.clip()
                let strength: CGFloat = i == 0 ? 0.36 : 0.24
                let ribbon = CGGradient(colorsSpace: space, colors: [ice.copy(alpha: 0)!,
                    ice.copy(alpha: strength)!, rose.copy(alpha: 0.12)!,
                    rose.copy(alpha: strength)!, rose.copy(alpha: 0)!] as CFArray, locations: nil)!
                c.drawLinearGradient(ribbon, start: CGPoint(x: mid - span, y: 0),
                                     end: CGPoint(x: mid + span, y: 0), options: [])
            }
            strand.name = "ribbon"
            sway(strand, index: i, span: span)
            let anchors: [CGFloat] = i == 0 ? [-0.74, -0.37, 0.21, 0.73] : [-0.48, 0.52]
            for t in anchors {
                ride(strand, at: t, seconds: i == 0 ? 10.8 : 12.6, point: ribbonPoint) { p in
                    haze(p.x, p.y, 14, 6, t < 0 ? lilac : rose, 0.23)
                    star(p.x, p.y, sky.next(3.2, 5.2), .white, 0.86)
                }
            }
        }
        for _ in 0..<Int(span * 0.34) {
            let t = sky.next(-0.95, 0.95)
            dot(mid + t * span, wave(t) + sky.next(-7, 7), sky.next(0.32, 0.85), ice, sky.next(0.10, 0.44))
        }
        field.contents = background.makeImage()
        if animated {
            addTwinkles(to: parent, scale: scale)
            Celestial.showers(in: field, height: height, scale: scale, palette: palette)
        }
    }

    static func addTwinkles(to parent: CALayer, scale: CGFloat) {
        var sky = Sky(seed: 0x57AB)
        var x = sky.next(46, 98)
        while x < parent.bounds.width {
            let fleck = CAShapeLayer()
            let r = sky.next(2.5, 4.6)
            fleck.bounds = CGRect(x: -r, y: -r, width: r * 2, height: r * 2)
            let alongTop = sky.next(0, 1) < 0.36
            let y = alongTop ? parent.bounds.height - sky.next(1, 4) : drop + sky.next(1.5, 3.5)
            fleck.position = CGPoint(x: x, y: y)
            fleck.contentsScale = scale
            let path = CGMutablePath()
            for i in 0..<8 {
                let a = CGFloat(i) * .pi / 4
                let radius = i.isMultiple(of: 2) ? r : r * 0.25
                let point = CGPoint(x: radius * cos(a), y: radius * sin(a))
                if i == 0 { path.move(to: point) } else { path.addLine(to: point) }
            }
            path.closeSubpath()
            fleck.path = path
            fleck.fillColor = CGColor.white
            fleck.opacity = 0.65
            parent.addSublayer(fleck)
            let shimmer = CAKeyframeAnimation(keyPath: "opacity")
            shimmer.values = [0.5, 0.50, 1, 0.61, 0.5]
            shimmer.keyTimes = [0, 0.32, 0.43, 0.55, 1]
            shimmer.duration = sky.next(3.4, 6.5)
            shimmer.timeOffset = sky.next(0, shimmer.duration)
            shimmer.repeatCount = .infinity
            shimmer.preferredFrameRateRange = CAFrameRateRange(minimum: 8, maximum: 20, preferred: 15)
            fleck.add(shimmer, forKey: "twinkle")
            x += sky.next(97, 227)
        }
    }
}
