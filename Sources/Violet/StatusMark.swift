import AppKit

@MainActor
enum StatusMark {
    // A crescent and a glint above two flowing ridges, drawn directly at menu size.
    static func image() -> NSImage {
        let image = NSImage(size: NSSize(width: 19, height: 18), flipped: false) { _ in
            let c = NSGraphicsContext.current!.cgContext
            c.setFillColor(NSColor.black.cgColor)
            c.move(to: CGPoint(x: 10.3, y: 17))
            c.addCurve(to: CGPoint(x: 2.4, y: 7.5), control1: CGPoint(x: 4.9, y: 17.2), control2: CGPoint(x: 1.1, y: 12.7))
            c.addCurve(to: CGPoint(x: 7.6, y: 8.5), control1: CGPoint(x: 4.2, y: 8.5), control2: CGPoint(x: 6.3, y: 8.7))
            c.addCurve(to: CGPoint(x: 10.3, y: 17), control1: CGPoint(x: 5.5, y: 11.6), control2: CGPoint(x: 6.9, y: 15.1))
            c.fillPath()
            c.move(to: CGPoint(x: 13.8,y: 16.5))
            for (x,y,u,v) in [(18.0,12.4,14.3,12.9),(13.8,8.3,14.3,11.9),(9.6,12.4,13.3,11.9),(13.8,16.5,13.3,12.9)] {
                c.addQuadCurve(to: CGPoint(x:x,y:y),control:CGPoint(x:u,y:v))
            }
            c.fillPath()
            for offset: CGFloat in [0, -3.4] {
                c.move(to: CGPoint(x: 0.8, y: 4.1 + offset))
                c.addCurve(to: CGPoint(x: 18.4, y: 7.4 + offset), control1: CGPoint(x: 7.6, y: 11.1 + offset), control2: CGPoint(x: 11, y: 2.4 + offset))
                c.addCurve(to: CGPoint(x: 0.8, y: 4.1 + offset), control1: CGPoint(x: 12, y: -1.9 + offset), control2: CGPoint(x: 7, y: 7.3 + offset))
                c.fillPath()
            }
            return true
        }
        image.isTemplate = true
        image.accessibilityDescription = "Violet"
        return image
    }

    static func thumbnail(_ url: URL?) -> NSImage? {
        guard let url, let photo = NSImage(contentsOf: url), photo.size.height > 0 else { return nil }
        let size = NSSize(width: 56, height: 32)
        return NSImage(size: size, flipped: false) { bounds in
            NSBezierPath(roundedRect: bounds, xRadius: 5, yRadius: 5).addClip()
            let ratio = max(bounds.width/photo.size.width, bounds.height/photo.size.height)
            let w = photo.size.width*ratio, h = photo.size.height*ratio
            photo.draw(in: CGRect(x: bounds.midX-w/2,y: bounds.midY-h/2,width:w,height:h))
            return true
        }
    }
}
