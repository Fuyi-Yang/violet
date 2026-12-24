import AppKit

/// Moonlit Lotus uses one Core Animation timeline for the swimmer, the
/// depression in the water and the ornaments. All dimensions are in points.
struct WaterDragon {
    let width: CGFloat
    let height: CGFloat
    let speed: CGFloat
    var period: Double { crossing + 12 }
    let scale: CGFloat
    private let lead: Double = 1.15
    private static let wavelength: CGFloat = 116
    private static let halfChord: CGFloat = 116
    private static let arcSpan = 1.25 * halfChord
    private static let halfWidth = Int(arcSpan) + 7
    private static let depth: CGFloat = 7
    private static let wakeRadius = (halfChord*halfChord + depth*depth)/(2*depth)
    private var margin: CGFloat { CGFloat(Self.halfWidth) * scale }
    private var halfWake: CGFloat { Self.arcSpan * scale }
    private static let fps = CAFrameRateRange(minimum: 20, maximum: 60, preferred: 30)

    init(width: CGFloat, height: CGFloat) {
        self.width = width
        self.height = height
        scale = min(1.1, (height - 1) / 30)
        speed = min(82, max(61, width / 25))
    }

    var crossing: Double { (width + 2 * margin) / speed }
    // A shallow circular arc under the entire swimmer. Ease its two ends
    // into the flat surface with zero velocity at entry and release.
    private static func arc(_ distance: CGFloat) -> CGFloat {
        let u = abs(distance) / halfChord
        guard u < 1.25 else { return 0 }
        let edge = max(0, u - 0.75)
        let x = halfChord * (u - edge*edge)
        return (wakeRadius - depth) - sqrt(wakeRadius*wakeRadius - x*x)
    }

    private func repeatPass(_ animations: [CAAnimation], on layer: CALayer) {
        let group = CAAnimationGroup()
        group.duration = period
        group.repeatCount = .infinity
        group.preferredFrameRateRange = Self.fps
        group.animations = animations
        layer.add(group, forKey: "dragonPass")
    }

    /// Translate ornaments without replacing their usual sway or shimmer.
    /// A thread grows from each stationary attachment as the ornament dips.
    func respond(_ layer: CALayer, in canvas: CALayer, depth: CGFloat,
                 anchors: [CGFloat] = [], color: CGColor) {
        let x = layer.position.x
        let values = (0...96).map { i -> CGFloat in
            let distance = (CGFloat(i)/48 - 1) * Self.arcSpan
            return depth * Self.arc(distance) / Self.depth
        }
        let dip = CAKeyframeAnimation(keyPath: "position.y")
        dip.isAdditive = true
        dip.values = values
        dip.duration = 2 * halfWake / speed
        dip.beginTime = lead + (x + margin - halfWake) / speed
        repeatPass([dip], on: layer)
        for dx in anchors {
            let thread = CALayer()
            thread.name = "wakeThread"
            thread.anchorPoint = CGPoint(x: 0.5, y: 1)
            thread.position = CGPoint(x: x+dx, y: 0)
            thread.bounds = CGRect(x: 0, y: 0, width: 0.9, height: 0)
            thread.backgroundColor = color.copy(alpha: 0.86)
            canvas.insertSublayer(thread, below: layer)
            let length = CAKeyframeAnimation(keyPath: "bounds.size.height")
            length.values = values.map { max(0, -$0) }
            length.beginTime = dip.beginTime
            length.duration = dip.duration
            repeatPass([length], on: thread)
        }
    }

    // Cover the straight seam beneath the swimmer, behind the ornaments.
    // Only the silhouette travels. The fill remains aligned with the bar.
    func installTide(in canvas: CALayer, palette: BarPalette) {
        let water = CAGradientLayer()
        water.name = "dragonTide"
        water.frame = CGRect(x: 0, y: -13, width: width, height: 26)
        water.startPoint = CGPoint(x: 0, y: 0.5)
        water.endPoint = CGPoint(x: 1, y: 0.5)
        water.backgroundColor = CGColor(srgbRed: 0.045, green: 0.12, blue: 0.16, alpha: 0.94)
        water.colors = palette.tintColors
        water.locations = BarPalette.tintLocations
        canvas.addSublayer(water)

        // Let a little of the jade light collect in the deeper water.
        let depth = CAGradientLayer()
        depth.frame = water.bounds
        depth.startPoint = CGPoint(x: 0.5, y: 0.65)
        depth.endPoint = CGPoint(x: 0.5, y: 0.23)
        depth.colors = [0, 0.08, 0.32].map { palette.left.copy(alpha: $0)! }
        water.addSublayer(depth)

        let wake = CALayer()
        wake.name = "dragonWake"
        wake.bounds = CGRect(x: 0, y: 0, width: 2*margin, height: 26)
        wake.position = CGPoint(x: -margin, y: water.bounds.midY)
        wake.contents = Self.bitmap(2*Self.halfWidth, 26) { c in
            let edge = Int(Self.arcSpan)
            c.translateBy(x: CGFloat(Self.halfWidth), y: 13)
            c.move(to: CGPoint(x: -edge, y: 0))
            for x in (1-edge)...edge {
                c.addLine(to: CGPoint(x: CGFloat(x), y: Self.arc(CGFloat(x))))
            }
            c.addLine(to: CGPoint(x: edge, y: 7))
            c.addLine(to: CGPoint(x: -edge, y: 7))
            c.clip()
            // Feather the shoulders and the join into the menu tint.
            let fade = CGGradient(colorsSpace: CGColorSpaceCreateDeviceGray(),
                                  colors: [0, 1, 1, 0].map { CGColor(gray: 1, alpha: $0) } as CFArray,
                                  locations: [0, 0.21, 0.79, 1])!
            c.drawLinearGradient(fade, start: CGPoint(x: -edge, y: 0), end: CGPoint(x: edge, y: 0), options: [])
            c.setBlendMode(.destinationIn)
            let blend = CGGradient(colorsSpace: CGColorSpaceCreateDeviceGray(),
                                   colors: [0.76, 1, 1, 0].map { CGColor(gray: 1, alpha: $0) } as CFArray,
                                   locations: [0, 0.3, 0.58, 1])!
            c.drawLinearGradient(blend, start: CGPoint(x: 0, y: -7), end: CGPoint(x: 0, y: 7), options: [])
        }
        water.mask = wake
        let run = CABasicAnimation(keyPath: "position.x")
        run.fromValue = -margin
        run.toValue = width + margin
        run.beginTime = lead
        run.duration = crossing
        repeatPass([run], on: wake)
    }

    func install(in canvas: CALayer) {
        let dragon = CALayer()
        dragon.name = "waterDragon"
        dragon.bounds = CGRect(x: 0, y: 0, width: 182*scale, height: 30*scale)
        dragon.position = CGPoint(x: -margin, y: height/2)
        canvas.addSublayer(dragon)
        let glide = CAKeyframeAnimation(keyPath: "position")
        glide.values = [dragon.position, CGPoint(x: width + margin, y: height/2)].map { NSValue(point: $0) }
        glide.duration = crossing
        glide.beginTime = lead
        let swim = CAKeyframeAnimation(keyPath: "contents")
        swim.values = Self.frames
        swim.calculationMode = .discrete
        // Advance one wavelength per cycle so each point of the body
        // passes through the same bend as the head at that screen position.
        swim.duration = Self.wavelength * scale / speed
        swim.repeatDuration = crossing
        swim.beginTime = lead
        // Leave more contrast for the application menus and status items.
        let light = CAKeyframeAnimation(keyPath: "opacity")
        let edge = min(440, width * 0.32)
        let fade = min(160, width * 0.11)
        let stops = [-margin, edge, edge+fade, width-edge-fade, width-edge, width+margin]
        light.keyTimes = stops.map { NSNumber(value: ($0+margin)/(width+2*margin)) }
        light.values = [0.44, 0.44, 0.93, 0.93, 0.44, 0.44]
        light.duration = crossing
        light.beginTime = lead
        repeatPass([glide, swim, light], on: dragon)
    }

    // The small hand-drawn poses are shared by every display. No display
    // link, timers, or new bitmap allocations during playback.
    private static let frames = (0..<60).map { index in
        bitmap(182,30) { c in
            c.translateBy(x: 8, y: 0) // clearance for the forward whisker
            draw(c, phase: 2 * .pi * CGFloat(index) / 60)
        }
    }

    private static func bitmap(_ w: Int, _ h: Int, _ draw: (CGContext) -> Void) -> CGImage {
        let c = CGContext(data: nil, width: w*2, height: h*2, bitsPerComponent: 8, bytesPerRow: 0,
                          space: CGColorSpace(name: CGColorSpace.sRGB)!,
                          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        c.scaleBy(x: 2, y: 2)
        c.setLineCap(.round)
        c.setLineJoin(.round)
        draw(c)
        return c.makeImage()!
    }

    private static let deep = CGColor(srgbRed: 0.025, green: 0.21, blue: 0.29, alpha: 1)
    private static let jade = CGColor(srgbRed: 0.10, green: 0.77, blue: 0.75, alpha: 1)
    private static let ice = CGColor(srgbRed: 0.77, green: 1, blue: 0.98, alpha: 1)

    private static func draw(_ c: CGContext, phase: CGFloat) {
        typealias P = CGPoint
        func point(_ x: CGFloat,_ y: CGFloat) -> P { P(x:x, y:y) }
        func dot(_ x: CGFloat,_ y: CGFloat,_ r: CGFloat,_ color: CGColor) {
            c.setFillColor(color)
            c.fillEllipse(in: CGRect(x:x-r,y:y-r,width:r*2,height:r*2))
        }
        func stroke(_ ink: CGColor,_ width: CGFloat) {
            c.setLineWidth(width)
            c.setStrokeColor(ink)
            c.strokePath()
        }
        func fill(_ color: CGColor) {
            c.setFillColor(color)
            c.fillPath()
        }
        let neck: CGFloat = 137
        let length = 133
        // Signed distance from the neck. Negative distances lead the head.
        func spine(_ s: CGFloat) -> CGFloat {
            let theta = phase - s * (2 * .pi / wavelength)
            return 13.6 + 5.1*sin(theta) + 0.48*sin(2*theta+0.65)
        }
        func radius(_ s: CGFloat) -> CGFloat {
            let taper = max(0,1-s/CGFloat(length))
            return 4.5*pow(taper,0.62)
        }
        func ribbon(_ top: CGFloat,_ bottom: CGFloat,_ color: CGColor) {
            c.move(to:point(neck,spine(0)+top*radius(0)))
            for i in 1...length {
                let s=CGFloat(i)
                c.addLine(to:point(neck-s,spine(s)+top*radius(s)))
            }
            for i in (0...length).reversed() {
                let s=CGFloat(i)
                c.addLine(to:point(neck-s,spine(s)+bottom*radius(s)))
            }
            fill(color)
        }
        c.saveGState()
        c.setShadow(offset: .zero, blur: 3, color: jade)
        ribbon(1.08,-1.10,deep)
        c.restoreGState()
        ribbon(0.63,-0.92,jade)
        ribbon(-0.38,-0.85,ice)
        ribbon(0.71,0.18,CGColor(srgbRed:0.035,green:0.49,blue:0.57,alpha:1))
        for j in 0..<16 {
            let s=CGFloat(j)*6.4+7
            let x=neck-s, y=spine(s), r=radius(s)
            c.move(to:point(x,y+0.48*r))
            c.addQuadCurve(to:point(x-10,spine(s+10)+1.48*r),control:point(x-5,y+1.45*r))
            c.addQuadCurve(to:point(x,y+0.48*r),control:point(x-4,y+0.42*r))
            fill(j%3==0 ? ice:jade)
            c.move(to:point(x,y-0.45*r))
            c.addQuadCurve(to:point(x-2,y+0.18*r),control:point(x-2.3,y-0.29*r))
            stroke(ice.copy(alpha:0.74)!,0.55)
        }
        for k: CGFloat in [-1,1] {
            let y=spine(133)+k*4
            c.move(to:point(33,spine(104)))
            c.addCurve(to:point(4,y),control1:point(19,spine(118)+k*6),control2:point(16,spine(121)+k))
            c.addQuadCurve(to:point(33,spine(104)),control:point(15,spine(122)))
            fill(k>0 ? jade : ice)
        }
        for i in 0..<11 {
            let s=CGFloat(i)*10+17
            let y=spine(s)+(i.isMultiple(of: 2) ? 1 : -1)*(radius(s)+2.35)
            dot(neck-s, y, 0.64+0.34*sin(phase+2*s), ice)
        }
        // The head follows the same turn as the neck. Leave a little room
        // for the antlers on the upstroke and the lower jaw on the downstroke.
        let headY = 14.1 + 0.88 * (spine(0) - 13.6)
        let heading = atan2(spine(-16)-spine(0),16)
        let turn = CGAffineTransform(rotationAngle: heading)
        let ink = CGColor(srgbRed: 0.022, green: 0.115, blue: 0.18, alpha: 1)
        let mint = CGColor(srgbRed: 0.37, green: 0.94, blue: 0.91, alpha: 1)
        let silver = CGColor(srgbRed: 0.50, green: 0.76, blue: 0.81, alpha: 1)
        let coral = CGColor(srgbRed: 1, green: 0.37, blue: 0.29, alpha: 1)
        c.translateBy(x:neck-1,y:headY)

        func polygon(_ xy:[CGFloat],_ color:CGColor) {
            c.move(to:point(xy[0],xy[1]))
            for i in stride(from:2,to:xy.count,by:2) { c.addLine(to:point(xy[i],xy[i+1])) }
            c.closePath()
            fill(color)
        }
        func face(_ x: CGFloat, _ y: CGFloat) -> P { point(x,y).applying(turn) }
        func trailing(_ distance: CGFloat, _ lift: CGFloat) -> P {
            point(-distance, spine(distance+1)-headY+lift)
        }
        // Long, flame-shaped locks flow back from the cheek. Their roots
        // turn with the skull while the tips stream along the moving spine.
        func lock(_ root: CGFloat, _ reach: CGFloat, _ lift: CGFloat, _ curl: CGFloat, _ color: CGColor) {
            let tip = lift + 0.85*sin(phase+reach*0.36)
            c.move(to:face(6,root))
            c.addCurve(to:trailing(reach,tip), control1:face(-8,root+curl),
                       control2:trailing(reach*0.73,tip-curl*0.65))
            c.addCurve(to:face(4,root-1.6),control1:trailing(reach*0.62,tip-curl),
                       control2:face(-7,root-4))
            fill(color)
        }
        lock(4,31,6.8,5,ink)
        lock(3.3,24,6.1,4,deep)
        lock(2.8,28,3.7,5,jade)
        lock(1.1,23,1,4.9,mint)
        lock(0.4,30,-2.6,3,jade)
        lock(-1,22,-5.7,2,mint)
        lock(-2.3,15,-6.7,1.3,ice)
        c.move(to:face(2,-1))
        c.addCurve(to:trailing(22,0),control1:face(-6,2),control2:trailing(14,-2))
        c.addQuadCurve(to:face(2,-1),control:trailing(10,2))
        fill(ice)

        // The two swept, branching ice horns are separated by negative
        // space. Keep their tips inside the bar as the head pitches.
        func horn(_ x: CGFloat, _ y: CGFloat) -> P {
            let p = face(x,y)
            let reach = (y-4)/11
            let tip = 29.2 - headY - 0.41*(18.7-headY) + 0.065*x*sin(heading)
            return point(p.x, p.y + reach*(tip-face(x,15).y))
        }
        c.move(to:face(5,3))
        c.addCurve(to:horn(-1,15),control1:horn(5,8),control2:horn(1,8))
        c.addCurve(to:horn(7,8.2),control1:horn(2,13.3),control2:horn(4,9))
        c.addQuadCurve(to:horn(8,11.7),control:horn(8.3,9.2))
        c.addQuadCurve(to:face(9,4),control:horn(10.5,9))
        fill(silver)
        c.move(to:face(6.3,4))
        c.addCurve(to:horn(-1,15),control1:horn(6,9),control2:horn(-0.3,10))
        c.addCurve(to:face(8.6,4),control1:horn(3,11.5),control2:horn(6,8.5))
        fill(ice)
        c.move(to:face(3,2))
        c.addCurve(to:horn(-27,15),control1:horn(-5,11),control2:horn(-20,6))
        c.addCurve(to:horn(-9,10.4),control1:horn(-19,10.5),control2:horn(-16,11))
        c.addQuadCurve(to:horn(-13,14.8),control:horn(-12,12))
        c.addQuadCurve(to:horn(-3.8,9),control:horn(-9,12))
        c.addLine(to:horn(-5,12.6))
        c.addQuadCurve(to:face(4,4),control:horn(0,9))
        fill(ice)
        c.move(to:face(1,4))
        c.addQuadCurve(to:horn(-19,10.8),control:horn(-7,7.6))
        c.addQuadCurve(to:face(2,3.4),control:horn(-4,9.6))
        fill(silver)

        c.saveGState()
        c.rotate(by:heading)
        // Angular cheek guards, a raised nasal bridge and an open jaw.
        polygon([-8,1,-3,4,3,4,8,6,13,4,15,1,20,0.2,23,1.5,26,0,25,-3,
                 20,-3.7,15,-3,10,-3.3,16,-5,22,-4.5,20,-7,13,-7.2,5,-4,-3,-3],ink)
        polygon([2,-2.4,8,-2.6,14,-5.4,21,-5,19,-6.5,13,-6.5,5,-4.4],mint)
        polygon([4,-3,13,-6.5,19,-6.5,16,-7.3,11,-6.8],ice)
        polygon([16,-2.1,18,-2,17,-4.6],ice)
        polygon([21,-2,23,-2.6,21,-4.5],ice)
        polygon([6,4.3,11,4.6,15,1,20,0.2,23,1.5,25.4,0,24,-2.6,19,-2.9,
                 14,-2,10,-2.8,6,-1],jade)
        polygon([9,4.4,12,4.3,16,1.2,20,0.2,23,1.5,25,0.3,22,0.4,20,-0.6,15,0],ice)
        polygon([11,-1,17,-1.8,24,-1.5,24,-2.4,20,-2.9,13,-2.5],mint)
        polygon([20.6,-0.6,23.7,0.2,23,-1.1,21.5,-1.5],ink)
        // A dark swept temple, coral eye and luminous brow like the lake dragon.
        polygon([-13,5,-6,4,-8,6.5,1,4,5,5.8,10,2.4,12,-1,6,-1.8,-3,0],ink)
        polygon([-12,5,-5,3,2,3.4,6,2,-3,2],silver)
        polygon([-8,3.8,-3,2.4,-1,0.3,-5,1.7],deep)
        polygon([-10,1,-2,1,5,-1.7,9,-3.2,1,-2.3],mint)
        polygon([-9,-2,-3,-1.8,6,-3.1,-2,-4.6],ice)
        polygon([0,2.4,7,1.6,10,-0.5,4,-0.1],coral)
        polygon([5.2,1.5,8,1,9.6,-0.3,6,0.2],ice)
        polygon([-3,5.8,2,5,6,6.5,10,4.7,12,2.3,6,3.3,2,3.5],deep)
        polygon([-4,6.6,2,5,6,6.5,11,4.3,6,4.8,4,3.8,0,4.6],mint)
        polygon([10,6.4,12,4.7,14,5,13,3.2,14.6,2,12,2.4,10.7,1,10.8,3,9,3.8,11,4],ice)
        c.restoreGState()

        // Thin luminous barbels unfurl clear of the eye and jaw.
        c.move(to:face(23,-1.6))
        c.addCurve(to:trailing(34,-5.7+sin(phase)),control1:face(23,-11),control2:trailing(19,-4.7))
        stroke(ice,0.73)
        c.move(to:face(23.6,-1.6))
        c.addCurve(to:point(36,8+sin(phase)),control1:face(31,-2),
                   control2:point(29,9+sin(phase)))
        stroke(ice,0.72)
    }
}
