import AppKit

/// Small, independent ornaments and shooting stars above the separator.
/// Artwork is rasterized at setup. Only layer properties change during playback.
enum Celestial {
    enum Motif: String, CaseIterable {
        case crescent, blossom, constellation, prism, dipper

        var floats: Bool { self == .constellation || self == .dipper }
    }

    // Handle first, then clockwise from the bowl's inner corner.
    private static let dipper = [
        CGPoint(x: -17, y: 1.5), CGPoint(x: -11, y: 4.5), CGPoint(x: -5, y: 3.6),
        CGPoint(x: 1, y: 1), CGPoint(x: 17, y: 3.5), CGPoint(x: 14, y: -4.5), CGPoint(x: 4, y: -5)
    ]

    private static let epoch = CACurrentMediaTime()
    private static let silver = CGColor(srgbRed: 0.87, green: 0.93, blue: 1, alpha: 1)
    // Share a fresh sequence across displays. Core Animation advances it
    // between flights without waking the app to pick a new angle.
    private static let tilts = (0..<1024).map { _ in Double.random(in: 0 ..< .pi) }

    private static func track(_ layer: CALayer, _ key: String, _ values: [Any],
                              duration: Double, offset: Double, times: [Double]? = nil) {
        let animation = CAKeyframeAnimation(keyPath: key)
        animation.values = values
        animation.duration = duration
        animation.timeOffset = offset
        animation.keyTimes = times?.map { NSNumber(value: $0) }
        animation.repeatCount = .infinity
        animation.preferredFrameRateRange = CAFrameRateRange(minimum: 15, maximum: 30, preferred: 24)
        layer.add(animation, forKey: key)
    }

    private static func sprite(_ rect: CGRect, on parent: CALayer, scale: CGFloat,
                               _ draw: (CGContext) -> Void) -> CALayer {
        let density = max(2, scale)
        let c = CGContext(data: nil, width: Int(ceil(rect.width * density)), height: Int(ceil(rect.height * density)),
                          bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        c.scaleBy(x: density, y: density)
        c.setLineCap(.round)
        c.setLineJoin(.round)
        c.setLineWidth(0.88)
        draw(c)
        let layer = CALayer()
        layer.frame = rect
        layer.contentsScale = density
        layer.contents = c.makeImage()
        parent.addSublayer(layer)
        return layer
    }

    static func decorate(_ motif: Motif, at x: CGFloat, on field: CALayer, scale: CGFloat,
                         animated: Bool, ink: CGColor, hue: CGColor, phase: Double) {
        let group = CALayer()
        group.name = motif.rawValue
        group.position = CGPoint(x: x, y: 0)
        field.addSublayer(group)
        func pulse(_ layer: CALayer, _ key: String, _ values: [CGFloat], _ seconds: Double) {
            guard animated else { return }
            track(layer, key, values, duration: seconds, offset: phase)
        }
        let body = sprite(CGRect(x: -20, y: -16, width: 40, height: 16), on: group, scale: scale) { c in
            c.translateBy(x: 20, y: 8)
            c.setStrokeColor(ink)
            c.setFillColor(ink)
            c.setShadow(offset: .zero, blur: 2.5, color: hue.copy(alpha: 0.86))
            func bead(_ x: CGFloat, _ y: CGFloat, _ r: CGFloat) {
                c.fillEllipse(in: CGRect(x: x-r, y: y-r, width: 2*r, height: 2*r))
            }
            switch motif {
            case .crescent:
                c.rotate(by: 0.45)
                c.move(to: CGPoint(x: 2.4, y: 5.4))
                c.addCurve(to: CGPoint(x: 2.4, y: -5.4), control1: CGPoint(x: -7.8, y: 6.4),
                           control2: CGPoint(x: -7.8, y: -6.4))
                c.addCurve(to: CGPoint(x: 2.4, y: 5.4), control1: CGPoint(x: -3.6, y: -4.1),
                           control2: CGPoint(x: -3.6, y: 4.1))
                c.fillPath()
            case .blossom:
                c.setFillColor(ink.copy(alpha: 0.68)!)
                for _ in 0..<5 {
                    c.fillEllipse(in: CGRect(x: -1.8, y: 0.4, width: 3.6, height: 5.5))
                    c.rotate(by: 2 * .pi / 5)
                }
                c.setFillColor(.white)
                bead(0, 0, 1.25)
            case .constellation, .dipper:
                let points = motif == .dipper ? dipper : [
                    CGPoint(x: -18, y: 2), CGPoint(x: -10, y: -3), CGPoint(x: -2, y: 1),
                    CGPoint(x: 7, y: -4), CGPoint(x: 17, y: 4)
                ]
                c.setLineWidth(0.65)
                c.addLines(between: points)
                if motif == .dipper { c.addLine(to: dipper[3]) }
                c.strokePath()
                c.setFillColor(silver)
                for (i, p) in points.enumerated() { bead(p.x, p.y, i.isMultiple(of: 2) ? 1.32 : 0.95) }
            case .prism:
                // The bright core stays visible as the two facets turn edge-on.
                c.setFillColor(silver)
                bead(0, 0, 1.4)
            }
        }
        body.name = "charm"
        // Local y=0 is the separator. Only constellations float freely.
        switch motif {
        case .crescent:
            let thread = sprite(CGRect(x: -4, y: -9, width: 8, height: 10), on: group, scale: scale) { c in
                c.setStrokeColor(ink)
                c.move(to: CGPoint(x: 4, y: 9.5))
                c.addLine(to: CGPoint(x: 1.4, y: 1))
                c.strokePath()
                c.setFillColor(silver)
                c.fillEllipse(in: CGRect(x: 2, y: 4.8, width: 1.8, height: 1.8))
            }
            thread.name = "tether"
            thread.zPosition = -1
            pulse(group, "transform.rotation.z", [-0.24, -0.14, 0.12, 0.26, 0.12, -0.14, -0.24], 7.6)
        case .blossom:
            // The stem pivots at the bar and extends to the flower center.
            // Polar coordinates keep the stem and flower joined during interpolation.
            let stem = sprite(CGRect(x: -4, y: -8, width: 8, height: 8), on: group, scale: scale) { c in
                c.setStrokeColor(ink)
                c.move(to: CGPoint(x: 4, y: 8))
                c.addQuadCurve(to: CGPoint(x: 4, y: 0), control: CGPoint(x: 1.1, y: 4.4))
                c.strokePath()
                c.setFillColor(ink)
                c.fillEllipse(in: CGRect(x: 2.3, y: 4.6, width: 2.7, height: 1.3))
            }
            stem.name = "tether"
            stem.zPosition = -1
            stem.anchorPoint = CGPoint(x: 0.5, y: 1)
            stem.position = .zero
            guard animated else { return }
            let points = (0...96).map { step -> CGPoint in
                let a = 2 * CGFloat.pi * CGFloat(step) / 96
                return CGPoint(x: 10.5 * sin(a), y: -8 + 1.55 * sin(2 * a))
            }
            let distances = points.map { hypot($0.x, $0.y) }
            pulse(group, "transform.rotation.z", points.map { atan2($0.x, -$0.y) }, 9.6)
            pulse(stem, "transform.scale.y", distances.map { $0 / 8 }, 9.6)
            pulse(body, "position.y", distances.map { -$0 }, 9.6)
            pulse(body, "transform.rotation.z", [0, 2 * .pi], 19.2)
        case .constellation:
            pulse(body, "opacity", [0.9, 0.72, 1, 0.82, 0.9], 6.1)
        case .dipper:
            guard animated else { return }
            // Reuse one glint. Move it between stars only while fully transparent.
            let glint = sprite(CGRect(x: -5, y: -13, width: 10, height: 10), on: group, scale: scale) { c in
                c.setShadow(offset: .zero, blur: 3, color: ink)
                c.setFillColor(.white)
                c.translateBy(x: 5, y: 5)
                c.move(to: CGPoint(x: 0, y: 3.2))
                for i in 1..<8 {
                    c.rotate(by: .pi / 4)
                    c.addLine(to: CGPoint(x: 0, y: i.isMultiple(of: 2) ? 3.2 : 0.95))
                }
                c.fillPath()
            }
            glint.name = "dipperGlint"
            glint.opacity = 0
            let flash: [CGFloat] = [0, 0.4, 1, 0.55, 0.12, 0]
            var positions: [NSValue] = []
            var brightness: [CGFloat] = []
            for point in dipper {
                let position = NSValue(point: CGPoint(x: point.x, y: point.y - 8))
                positions += Array(repeating: position, count: flash.count)
                brightness += flash
            }
            positions.append(positions[0])
            brightness.append(0)
            track(glint, "position", positions, duration: 8.4, offset: phase)
            pulse(glint, "opacity", brightness, 8.4)
        case .prism:
            let chain = sprite(CGRect(x: -33, y: -8, width: 66, height: 9), on: group, scale: scale) { c in
                c.setStrokeColor(ink.copy(alpha: 0.85)!)
                for side: CGFloat in [-1, 1] {
                    c.move(to: CGPoint(x: 33 + 32 * side, y: 8.5))
                    c.addQuadCurve(to: CGPoint(x: 33, y: 4), control: CGPoint(x: 33 + 17 * side, y: -1))
                    c.strokePath()
                }
            }
            chain.name = "tether"
            chain.zPosition = -1
            // Tilt the spindle so the two side diamonds trace distinct front
            // and back arcs. Only the spindle turns, leaving the chain fixed.
            var view = CATransform3DIdentity
            view.m34 = -1 / 58
            body.sublayerTransform = CATransform3DRotate(view, 0.31, 1, 0, 0)
            let spindle = CATransformLayer()
            spindle.name = "spindle"
            spindle.position = CGPoint(x: body.bounds.midX, y: body.bounds.midY)
            body.addSublayer(spindle)
            for front in [true, false] {
                let face = sprite(CGRect(x: -14, y: -8, width: 28, height: 16), on: spindle, scale: scale) { c in
                    c.translateBy(x: 14, y: 8)
                    c.setShadow(offset: .zero, blur: 2, color: hue)
                    func diamond(_ x: CGFloat, _ h: CGFloat, _ color: CGColor) {
                        let w = 0.57 * h
                        c.addLines(between: [CGPoint(x: x, y: h), CGPoint(x: x+w, y: 0),
                                             CGPoint(x: x, y: -h), CGPoint(x: x-w, y: 0)])
                        c.closePath()
                        c.setStrokeColor(color)
                        c.setFillColor(hue.copy(alpha: 0.25)!)
                        c.drawPath(using: .fillStroke)
                    }
                    diamond(0, 6.2, front ? ink : silver)
                    if front {
                        diamond(-9, 2.9, ink)
                        diamond(9, 2.9, silver)
                    }
                }
                if !front { face.transform = CATransform3DMakeRotation(.pi / 2, 0, 1, 0) }
            }
            pulse(spindle, "transform.rotation.y", [0, 2 * .pi], 9.6)
        }
    }

    /// Reveal a stationary gradient through a moving clip, then let it decay
    /// after the head has crossed the upper edge. No timers or per-frame drawing.
    static func showers(in field: CALayer, height: CGFloat, scale: CGFloat, palette: BarPalette) {
        let width = field.bounds.width
        let locations: [CGFloat] = [0.30, 0.61, 0.18, 0.73]
        let colors = [palette.left, palette.center, palette.right]
        let interval = 4.0
        let period = interval * Double(locations.count)
        let elapsed = max(0, CACurrentMediaTime() - epoch)
        // Stagger independent timelines to give each trail time to fade
        // before the next path launches.
        let start = 1.0
        for (index, location) in locations.enumerated() {
            let offset = (elapsed + period - Double(index) * interval).truncatingRemainder(dividingBy: period)
            let run = min(width * 0.15, height * [4.8, 3.6, 5.4, 4.2][index])
            let duration = [0.92, 0.76, 1.04, 0.84][index] / 0.90
            let exit = start + duration
            let group = CALayer()
            group.name = "meteor"
            group.frame = CGRect(x: location * width - 8, y: 0, width: run + 16, height: height)
            group.masksToBounds = true
            // Mirror the head and its trail together. Both directions still
            // rise from the separator to the top of the bar.
            if !index.isMultiple(of: 2) {
                group.setAffineTransform(CGAffineTransform(scaleX: -1, y: 1))
            }
            field.addSublayer(group)
            let from = CGPoint(x: 8, y: 0)
            let to = CGPoint(x: 8 + run, y: height)
            let first = colors[index % 3]
            let last = colors[(index + 1) % 3]
            let trail = CALayer()
            trail.name = "trail"
            trail.anchorPoint = .zero
            trail.bounds = group.bounds
            trail.masksToBounds = true
            trail.opacity = 0
            group.addSublayer(trail)
            _ = sprite(group.bounds, on: trail, scale: scale) { c in
                let stops = [first.copy(alpha: 0.14)!, first, last, silver]
                let gradient = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB)!,
                                          colors: stops as CFArray, locations: [0, 0.35, 0.78, 1])!
                for (weight, opacity): (CGFloat, CGFloat) in [(6, 0.08), (2.8, 0.19), (1.0, 0.91)] {
                    c.saveGState()
                    c.setAlpha(opacity)
                    c.setLineWidth(weight)
                    c.move(to: from)
                    c.addLine(to: to)
                    c.replacePathWithStrokedPath()
                    c.clip()
                    c.drawLinearGradient(gradient, start: from, end: to, options: [])
                    c.restoreGState()
                }
            }
            // Scale the diamond and its glow together, independently of the trail.
            let head = sprite(CGRect(x: from.x - 14, y: -14, width: 28, height: 28), on: group, scale: scale) { c in
                c.translateBy(x: 14, y: 14)
                c.scaleBy(x: 0.88, y: 0.88)
                let glow = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB)!,
                                      colors: [silver, last.copy(alpha: 0.72)!, last.copy(alpha: 0.22)!,
                                               last.copy(alpha: 0)!] as CFArray,
                                      locations: [0, 0.23, 0.54, 1])!
                let haloOpacity: CGFloat = 0.88
                c.setAlpha(haloOpacity)
                c.drawRadialGradient(glow, startCenter: .zero, startRadius: 0,
                                     endCenter: .zero, endRadius: 14, options: [])
                c.setAlpha(1)
                c.setShadow(offset: .zero, blur: 3.52, color: CGColor(gray: 1, alpha: haloOpacity))
                c.scaleBy(x: 6, y: 7.2)
                c.move(to: CGPoint(x: 0, y: 1))
                for _ in 0..<4 {
                    c.addCurve(to: CGPoint(x: 1, y: 0), control1: CGPoint(x: 0.13, y: 0.37),
                               control2: CGPoint(x: 0.37, y: 0.13))
                    c.rotate(by: -.pi / 2)
                }
                c.closePath()
                c.setFillColor(.white)
                c.fillPath()
            }
            head.name = "head"
            head.opacity = 0
            // Only the head rotates. Step once per pass while it is invisible,
            // one second before launch, then hold the angle through the exit.
            let rotation = CAKeyframeAnimation(keyPath: "transform.rotation.z")
            let angles = stride(from: index, to: tilts.count, by: locations.count).map { tilts[$0] }
            rotation.values = angles
            rotation.calculationMode = .discrete
            rotation.keyTimes = angles.indices.map { NSNumber(value: Double($0) / Double(angles.count)) }
            rotation.duration = period * Double(angles.count)
            rotation.timeOffset = (elapsed + rotation.duration - Double(index) * interval)
                .truncatingRemainder(dividingBy: rotation.duration)
            rotation.repeatCount = .infinity
            head.add(rotation, forKey: "transform.rotation.z")
            let flight = [0, start, exit, period].map { $0 / period }
            track(head, "position", [from, from, to, to].map { NSValue(point: $0) },
                  duration: period, offset: offset, times: flight)
            track(head, "opacity", [0, 0, 1, 1, 0, 0], duration: period, offset: offset,
                  times: [0, start, start+0.055, exit-0.035, exit, period].map { $0 / period })
            track(trail, "bounds.size.width", [0, from.x, to.x, to.x],
                  duration: period, offset: offset, times: flight)
            track(trail, "opacity", [0, 0, 1, 1, 0.26, 0, 0], duration: period, offset: offset,
                  times: [0, start, start+0.10, exit, exit+0.55, exit+1.35, period].map { $0 / period })
        }
    }
}
