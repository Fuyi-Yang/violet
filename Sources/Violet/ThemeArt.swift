import AppKit

/// Only setup draws pixels. The compositor moves the small cached sprites.
enum ThemeArt {
    static func populate(_ layer: CALayer, art: BarArt, scale: CGFloat, palette: BarPalette, animated: Bool) {
        layer.name = "art." + art.rawValue
        if art == .starlight {
            Starlight.populate(layer, scale: scale, palette: palette, animated: animated)
            return
        }
        let w = layer.bounds.width
        let baseline = art.drop
        let h = layer.bounds.height - baseline
        let canvas = CALayer()
        canvas.anchorPoint = .zero
        canvas.position = CGPoint(x: 0, y: baseline)
        canvas.bounds = CGRect(x: 0, y: 0, width: w, height: h)
        layer.addSublayer(canvas)
        let white = CGColor(gray: 1, alpha: 1)
        func pearl(_ color: CGColor, _ mix: CGFloat) -> CGColor {
            NSColor(cgColor: color)!.blended(withFraction: mix, of: .white)!.cgColor
        }
        let light = pearl(palette.center, 0.58)
        let side = pearl(palette.right, 0.42)
        var seed: UInt64 = 0x51A77
        func random(_ a: CGFloat, _ b: CGFloat) -> CGFloat {
            seed = seed &* 6364136223846793005 &+ 1442695040888963407
            return a + (b - a) * CGFloat(seed >> 32) / CGFloat(UInt32.max)
        }
        func animate(_ part: CALayer, _ key: String, _ values: [CGFloat], _ duration: Double, _ phase: Double) {
            guard animated else { return }
            let track = CAKeyframeAnimation(keyPath: key)
            track.values = values
            track.duration = duration
            track.timeOffset = phase * duration
            track.repeatCount = .infinity
            track.preferredFrameRateRange = CAFrameRateRange(minimum: 10, maximum: 24, preferred: 18)
            part.add(track, forKey: key)
        }
        @discardableResult
        func sprite(_ name: String, _ x: CGFloat, _ y: CGFloat, _ width: CGFloat, _ height: CGFloat,
                    _ draw: (CGContext) -> Void) -> CALayer {
            let density = max(2,scale)
            let ctx = CGContext(data: nil, width: Int(ceil(width*density)), height: Int(ceil(height*density)),
                                bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
            ctx.scaleBy(x: density, y: density)
            ctx.translateBy(x: width/2, y: height/2)
            ctx.setLineCap(.round)
            ctx.setLineJoin(.round)
            draw(ctx)
            let part = CALayer()
            part.name = name
            part.bounds = CGRect(x: 0, y: 0, width: width, height: height)
            part.position = CGPoint(x: x, y: y)
            part.contentsScale = density
            part.contents = ctx.makeImage()
            canvas.addSublayer(part)
            return part
        }
        func line(_ c: CGContext, _ a: CGPoint, _ b: CGPoint, _ color: CGColor, _ weight: CGFloat) {
            c.setStrokeColor(color)
            c.setLineWidth(weight)
            c.move(to: a)
            c.addLine(to: b)
            c.strokePath()
        }

        // Long, low-contrast bands of light stay behind the readable text band.
        for (i, color) in [palette.left, palette.center, palette.right].enumerated() {
            let beam = CAGradientLayer()
            beam.name = "veil"
            let x = w * (0.14 + 0.36 * CGFloat(i))
            let span = max(160, w * 0.48)
            beam.bounds = CGRect(x: 0, y: 0, width: span, height: h)
            beam.position = CGPoint(x: x, y: h / 2)
            beam.startPoint = CGPoint(x: 0, y: 0.5)
            beam.endPoint = CGPoint(x: 1, y: 0.5)
            beam.colors = [0, art == .silk ? 0.18 : 0.08, 0].map { color.copy(alpha: $0)! }
            canvas.addSublayer(beam)
            let range = span * 0.35
            animate(beam, "position.x", [x-range, x, x+range, x, x-range], 19 + Double(i)*3, random(0,1))
        }
        if art == .silk { return }

        if art == .lotus {
            let jade = pearl(palette.left, 0.42)
            let gold = pearl(palette.center, 0.29)
            let dragon = animated ? WaterDragon(width: w, height: h) : nil
            // Two overlapping currents. The visible ends meet after one wavelength.
            for i in 0...1 {
                let period: CGFloat = i == 0 ? 226 : 159
                let length = ceil(w + 2 * period + 10)
                let stream = sprite("current", w/2, -3, length, 19) { c in
                    for step in 0...Int(length) {
                        let x = CGFloat(step) - length/2
                        let phase = x * 2 * .pi / period
                        let y = (i == 0 ? 2.9 : 1.7) * sin(phase) + 0.68 * cos(3 * phase + 0.6)
                        if step == 0 { c.move(to: CGPoint(x: x, y: y)) }
                        else { c.addLine(to: CGPoint(x: x, y: y)) }
                    }
                    c.setLineWidth(i == 0 ? 0.95 : 0.72)
                    c.setStrokeColor((i == 0 ? jade : gold).copy(alpha: i == 0 ? 0.83 : 0.6)!)
                    c.strokePath()
                }
                animate(stream, "position.x", [w/2, w/2 + (i == 0 ? period : -period)], i == 0 ? 15 : 19, 0)
            }

            dragon?.installTide(in: canvas, palette: palette)
            // A pearl in a pair of fine calibrated rings echoes the lunar dial.
            let center = w * 0.47
            let dial = sprite("moonDial", center, 0, 44, 32) { c in
                c.setStrokeColor(gold)
                c.setLineWidth(0.75)
                c.addArc(center: .zero, radius: 12, startAngle: -.pi, endAngle: 0, clockwise: false)
                c.strokePath()
                for i in 0...12 {
                    let a = CGFloat(i) * .pi / 12
                    let r: CGFloat = i.isMultiple(of: 3) ? 15 : 13.4
                    line(c, CGPoint(x: 12*cos(a), y: -12*sin(a)), CGPoint(x: r*cos(a), y: -r*sin(a)), gold, 0.75)
                }
                c.setFillColor(light)
                c.setShadow(offset: .zero, blur: 9, color: palette.center)
                c.fillEllipse(in: CGRect(x: -5.5, y: -8, width: 11, height: 11))
            }
            animate(dial, "opacity", [0.76, 1, 0.76], 6, 0)
            dragon?.respond(dial, in: canvas, depth: 6, anchors: [-12, 12], color: gold)

            var x = random(56, 138)
            var index = 0
            while x < w - 20 {
                if abs(x - center) < 89 { x = center + random(100, 155) }
                if x > w - 20 { break }
                let phase = random(0, 1)
                if index.isMultiple(of: 3) {
                    // Rotate around the point where the blossom meets the water.
                    let spread = random(0.77, 1.06)
                    let flower = sprite("waterLotus", x, 0, 48, 32) { c in
                        c.translateBy(x: 0, y: -11)
                        c.setShadow(offset: .zero, blur: 5, color: palette.left)
                        for petal in [-2, 2, -1, 1, 0] {
                            c.saveGState()
                            c.rotate(by: CGFloat(petal)*0.58*spread)
                            let height = 13.2 - 0.65 * CGFloat(abs(petal))
                            c.move(to: .zero)
                            c.addCurve(to: CGPoint(x: 0, y: height), control1: CGPoint(x: -4.2, y: 3),
                                       control2: CGPoint(x: -3.3, y: height*0.69))
                            c.addCurve(to: .zero, control1: CGPoint(x: 3.3, y: height*0.69),
                                       control2: CGPoint(x: 4.2, y: 3))
                            c.setFillColor([light, white, jade][abs(petal)])
                            c.setStrokeColor(palette.left.copy(alpha: 0.8)!)
                            c.setLineWidth(0.6)
                            c.drawPath(using: .fillStroke)
                            c.restoreGState()
                        }
                        line(c, CGPoint(x: -15,y: -1), CGPoint(x: 15,y: -1), gold, 0.75)
                        line(c, CGPoint(x: -7,y: -3), CGPoint(x: 7,y: -3), jade, 0.8)
                    }
                    animate(flower, "transform.rotation.z", [0,0.075,0,-0.075,0], random(6,9), phase)
                    dragon?.respond(flower, in: canvas, depth: 6.5, anchors: [0], color: jade)
                } else if index % 3 == 1 {
                    let drop = sprite("jadeDrop", x, 0, 30, 32) { c in
                        line(c, .zero, CGPoint(x: 0,y: -5), gold, 0.9)
                        c.setShadow(offset: .zero, blur: 5, color: palette.left)
                        c.move(to: CGPoint(x: 0,y: -3))
                        c.addCurve(to: CGPoint(x: 0,y: -13), control1: CGPoint(x: -1.5,y: -6), control2: CGPoint(x: -7,y: -12))
                        c.addCurve(to: CGPoint(x: 0,y: -3), control1: CGPoint(x: 7,y: -12), control2: CGPoint(x: 1.5,y: -6))
                        c.setStrokeColor(jade)
                        c.setLineWidth(1)
                        c.setFillColor(palette.right.copy(alpha: 0.42)!)
                        c.drawPath(using: .fillStroke)
                        c.setFillColor(white)
                        c.fillEllipse(in: CGRect(x: -2, y: -11, width: 1.8, height: 2.7))
                    }
                    animate(drop,"transform.rotation.z", [0,0.27,0,-0.27,0], random(5,8),phase)
                    dragon?.respond(drop, in: canvas, depth: 8, anchors: [0], color: gold)
                } else {
                    let radius = random(22,38)
                    let pearlArc = sprite("pearlArc", x, 0, 92, 32) { c in
                        c.move(to: CGPoint(x: -radius, y: 0))
                        c.addQuadCurve(to: CGPoint(x: radius,y: 0), control: CGPoint(x: 0,y: -20))
                        c.setLineWidth(0.8)
                        c.setStrokeColor(gold)
                        c.strokePath()
                        c.setShadow(offset: .zero, blur: 5, color: palette.left)
                        for k in -1...1 {
                            let r: CGFloat = k == 0 ? 2.8 : 1.35
                            c.setFillColor(k == 0 ? jade : light)
                            c.fillEllipse(in:CGRect(x: CGFloat(k)*radius*0.4-r,y:(k == 0 ? -10 : -8.4)-r,width:2*r,height:2*r))
                        }
                    }
                    animate(pearlArc, "transform.scale.y", [1,0.7,1], random(5,8),phase)
                    dragon?.respond(pearlArc, in: canvas, depth: 7, anchors: [-radius, radius], color: gold)
                }
                x += random(109, 211)
                index += 1
            }
            // A few bubbles rise from the water, away from dense text.
            x = random(10,50)
            while x < w {
                let phase = random(0,1), length = random(5,11), r = random(0.85,2.1)
                let y = random(-9,h)
                let bubble = sprite("mist", x, y, 14, 14) { c in
                    c.setStrokeColor(jade)
                    c.setLineWidth(0.7)
                    c.setShadow(offset: .zero, blur: 3, color: palette.left)
                    c.strokeEllipse(in: CGRect(x: -r,y: -r,width: 2*r,height: 2*r))
                    c.setFillColor(white)
                    c.fillEllipse(in: CGRect(x: -r*0.8,y: r*0.2,width: 1,height: 1))
                }
                bubble.opacity = 0.43
                animate(bubble, "position.y", [-12,h+3], length, phase)
                animate(bubble, "position.x", [x,x+6,x,x-6,x], length, phase)
                animate(bubble, "opacity", [0,0.8,0.42,0.21,0], length, phase)
                dragon?.respond(bubble, in: canvas, depth: 3.6, color: jade)
                x += random(19,63)
            }
            dragon?.install(in: canvas)
            return
        }


        if art == .tides {
            // Two sliding wave trains, glimpses of reflected light and a setting sun.
            for i in 0..<2 {
                let wavelength: CGFloat = i == 0 ? 148 : 93
                let amp: CGFloat = i == 0 ? 2.3 : 1.65
                let wave = sprite("wave",w/2,-5,w+2*wavelength+8,16) { c in
                    let extent = Int(w/2 + wavelength + 2)
                    for p in -extent...extent {
                        let x = CGFloat(p)
                        let y = amp * (sin(x * 2 * .pi / wavelength) + 0.35*cos(x * 4 * .pi / wavelength)) + CGFloat(i*3-1)
                        if p == -extent { c.move(to: CGPoint(x:x,y:y)) } else { c.addLine(to: CGPoint(x:x,y:y)) }
                    }
                    c.setLineWidth(i == 0 ? 0.86 : 0.68)
                    c.setStrokeColor((i == 0 ? light : side).copy(alpha: i == 0 ? 0.8 : 0.6)!)
                    c.strokePath()
                }
                animate(wave, "position.x", [w/2, w/2 + (i == 0 ? wavelength : -wavelength)], i == 0 ? 17 : 13, 0)
            }
            sprite("sun",w*0.64,0,44,32) { c in
                c.setFillColor(light)
                c.setShadow(offset: .zero, blur: 10, color: palette.center)
                c.fillEllipse(in: CGRect(x:-6,y:-6,width:12,height:12))
                for i in 0..<3 {
                    let r = CGFloat(9-i*3), y = CGFloat(-8-i*2)
                    line(c,CGPoint(x:-r,y:y),CGPoint(x:r,y:y),light,0.9)
                }
            }
            for i in 0..<max(1,Int(w/310)) {
                let x = CGFloat(i)*310 + random(40,165)
                let flock = sprite("gulls",x,6,52,16) { c in
                    for (p,q,r): (CGFloat,CGFloat,CGFloat) in [(-14,1,5),(0,-2,7),(15,2,4)] {
                        c.move(to: CGPoint(x:p-r,y:q+2))
                        c.addQuadCurve(to: CGPoint(x:p,y:q-1), control: CGPoint(x:p-r*0.4,y:q+2))
                        c.addQuadCurve(to: CGPoint(x:p+r,y:q+2), control: CGPoint(x:p+r*0.4,y:q+2))
                        c.setLineWidth(0.9)
                        c.setStrokeColor(light)
                        c.strokePath()
                    }
                }
                let phase = random(0,1)
                flock.opacity = 0.72
                animate(flock,"position.x",[x-42,x+58],16,phase)
                animate(flock,"opacity",[0,0.7,0.8,0.7,0],16,phase)
            }
        }

        if art == .canopy || art == .petals {
            var x = random(28,85)
            while x < w {
                let direction: CGFloat = random(0,1) < 0.5 ? -1 : 1
                let sprig = sprite("sprig",x,0,58,32) { c in
                    c.scaleBy(x: direction, y: 1)
                    c.setStrokeColor(light)
                    c.setLineWidth(0.8)
                    c.move(to: .zero)
                    c.addQuadCurve(to: CGPoint(x:22,y:-9),control:CGPoint(x:8,y:-10))
                    c.strokePath()
                    for (dx,dy,angle): (CGFloat,CGFloat,CGFloat) in [(5,-4,-1.2),(9,-6,0.42),(15,-8,-0.7),(20,-9,0.22)] {
                        c.saveGState()
                        c.translateBy(x:dx,y:dy)
                        c.rotate(by:angle)
                        c.setFillColor(dx < 10 ? side : light)
                        if art == .petals {
                            for _ in 0..<5 {
                                c.fillEllipse(in:CGRect(x:-1.15,y:0,width:2.3,height:3.8))
                                c.rotate(by:2 * .pi/5)
                            }
                            c.setFillColor(white)
                            c.fillEllipse(in:CGRect(x:-1,y:-1,width:2,height:2))
                        } else {
                            c.move(to:.zero)
                            c.addQuadCurve(to:CGPoint(x:8,y:0),control:CGPoint(x:4,y:4.8))
                            c.addQuadCurve(to:.zero,control:CGPoint(x:3,y:-3.5))
                            c.fillPath()
                        }
                        c.restoreGState()
                    }
                }
                animate(sprig,"transform.rotation.z",[0,0.08,0,-0.07,0],random(5,9),random(0,1))
                x += random(94,225)
            }
        }

        let spacing: CGFloat = art == .rain ? 26 : art == .petals ? 52 : 33
        var x = random(8,24)
        while x < w {
            let y = random(0,1) < 0.6 ? random(-11,-3) : h - random(1,6)
            let r = random(0.7,1.55)
            let ink = random(0,1) < 0.64 ? light : side
            let phase = random(0,1)
            let duration = art == .rain ? random(2.5,5) : random(6,13)
            let part = sprite("drift", x, y, 20, 20) { c in
                c.setFillColor(ink)
                c.setShadow(offset: .zero, blur: 4, color: palette.center)
                switch art {
                case .petals:
                    c.rotate(by: random(-1,1))
                    c.move(to:CGPoint(x:0,y:-4*r))
                    c.addCurve(to:CGPoint(x:0,y:2*r),control1:CGPoint(x:-3*r,y:-r),control2:CGPoint(x:-3*r,y:5*r))
                    c.addCurve(to:CGPoint(x:0,y:-4*r),control1:CGPoint(x:3*r,y:5*r),control2:CGPoint(x:3*r,y:0))
                    c.fillPath()
                case .rain:
                    line(c,CGPoint(x:-1,y:-4*r),CGPoint(x:1,y:4*r),ink,0.9)
                case .tides:
                    line(c,CGPoint(x:-4*r,y:0),CGPoint(x:4*r,y:0),light,0.9)
                case .snow where r > 1.18:
                    for _ in 0..<3 {
                        line(c,CGPoint(x:-3*r,y:0),CGPoint(x:3*r,y:0),white,0.95)
                        c.rotate(by:.pi/3)
                    }
                case .embers:
                    line(c,CGPoint(x:0,y:-2*r),CGPoint(x:r,y:2*r),ink,1.2)
                default:
                    c.fillEllipse(in: CGRect(x:-r,y:-r,width:2*r,height:2*r))
                }
            }
            part.opacity = 0.68
            animate(part, "opacity", [0,0.4,0.93,0.72,0],duration,phase)
            if art == .canopy || art == .tides {
                let dx = random(5,16)
                animate(part,"position.x",[x,x+dx,x,x-dx,x],duration,phase)
                animate(part,"position.y",[y-2,y+2,y-2],duration,phase)
            } else {
                let dx: CGFloat = art == .rain ? -10 : random(8,48)
                let start: CGFloat = art == .embers ? -13 : h + 4
                let end: CGFloat = art == .embers ? h + 4 : -13
                animate(part,"position.x",[x,x+dx],duration,phase)
                animate(part,"position.y",[start,end],duration,phase)
                if art == .petals || art == .snow {
                    animate(part,"transform.rotation.z",[0,.pi,2 * .pi],duration,phase)
                }
                if art == .rain && r > 1.14 {
                    let ring = sprite("ripple",x+dx*0.85,-7,22,6) { c in
                        c.setLineWidth(0.75)
                        c.setStrokeColor(ink)
                        c.strokeEllipse(in:CGRect(x:-10,y:-2,width:20,height:4))
                    }
                    ring.opacity = 0.45
                    animate(ring,"transform.scale.x",[0.1,1],duration,(phase+0.14).truncatingRemainder(dividingBy:1))
                    animate(ring,"opacity",[0,0.7,0,0,0,0,0,0,0,0,0],duration,(phase+0.14).truncatingRemainder(dividingBy:1))
                }
            }
            x += random(spacing*0.48, spacing*1.52)
        }
    }
}
