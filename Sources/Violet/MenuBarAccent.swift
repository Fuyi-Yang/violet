import AppKit
import AVFoundation

enum BarStyle: String, CaseIterable {
    case glow, still, tint, line, off

    var decorated: Bool { self == .glow || self == .still }

    var title: String {
        switch self {
        case .glow: return "Theme · Animated"
        case .still: return "Theme · Still"
        case .tint: return "Gradient Only"
        case .line: return "Line Only"
        case .off: return "Off"
        }
    }
}

/// A separate, non-interactive surface. The system still owns all text and controls.
@MainActor
final class AccentWindow: NSWindow {
    private let canvas = CALayer()
    private let light = CALayer()
    private weak var artwork: CALayer?

    // Window alpha multiplies the group fade. Only the ornaments change speed.
    func adjust(opacity: Double, speed: Double) {
        alphaValue = opacity
        guard let artwork, artwork.speed != Float(speed) else { return }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        let now = CACurrentMediaTime()
        let local = artwork.convertTime(now, from: nil)
        artwork.beginTime = canvas.convertTime(now, from: nil)
        artwork.timeOffset = local
        artwork.speed = Float(speed)
        CATransaction.commit()
    }
    private(set) var highlighted = false
    private(set) var barFrame = CGRect.zero
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }

    init(rect: CGRect) {
        super.init(contentRect: rect, styleMask: .borderless, backing: .buffered, defer: false)
        isReleasedWhenClosed = false
        ignoresMouseEvents = true
        hasShadow = false
        isOpaque = false
        backgroundColor = .clear
        level = NSWindow.Level(rawValue: NSWindow.Level.statusBar.rawValue + 1)
        collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenNone]
        animationBehavior = .none
        canHide = false
        isExcludedFromWindowsMenu = true
        let host = NSView(frame: CGRect(origin: .zero, size: rect.size))
        canvas.masksToBounds = true
        host.layer = canvas
        host.wantsLayer = true
        contentView = host
        light.opacity = 0
    }

    // The seam stays inside the space reserved for the menu bar.
    // The broad gradient over native text stays translucent even during hover.
    func configure(rect: CGRect, scale: CGFloat, palette: BarPalette, style: BarStyle, art: BarArt = .starlight,
                   solidEdge: Bool = NSWorkspace.shared.accessibilityDisplayShouldReduceTransparency) {
        barFrame = rect
        let drop = style.decorated ? art.drop : 0
        let area = CGRect(x: rect.minX, y: rect.minY - drop, width: rect.width, height: rect.height + drop)
        setFrame(area, display: true)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        canvas.sublayers = nil
        canvas.contentsScale = scale
        let width = rect.width
        let height = rect.height
        let edgeHeight: CGFloat = style == .line ? 1 : 6
        let edge = CGRect(x: 0, y: drop, width: width, height: edgeHeight)
        let colors = [palette.left, palette.center, palette.right]
        func gradient(_ frame: CGRect, _ colors: [CGColor], on parent: CALayer) -> CAGradientLayer {
            let layer = CAGradientLayer()
            layer.frame = frame
            layer.contentsScale = scale
            layer.colors = colors
            layer.startPoint = CGPoint(x: 0, y: 0.5)
            layer.endPoint = CGPoint(x: 1, y: 0.5)
            parent.addSublayer(layer)
            return layer
        }
        func transparent(_ color: CGColor, _ alpha: CGFloat) -> CGColor {
            color.copy(alpha: alpha)!
        }
        let clear = CGColor(gray: 1, alpha: 0)
        let pearl = CGColor(gray: 1, alpha: 0.72)
        // Only fade upward into the tint. Keep the bottom pixel solid and
        // leave the hanging artwork outside the mask.
        func softenTop(_ layer: CALayer) {
            let fade = CAGradientLayer()
            fade.frame = layer.bounds
            fade.contentsScale = scale
            fade.startPoint = CGPoint(x: 0.5, y: 0)
            fade.endPoint = CGPoint(x: 0.5, y: 1)
            fade.colors = [1, 1, 0.71, 0.31, 0.06, 0].map { CGColor(gray: 1, alpha: $0) }
            fade.locations = [0, 0.125, 0.325, 0.55, 0.80, 1]
            layer.mask = fade
        }
        if style != .line {
            let band = CGRect(x: 0, y: drop + 1, width: width, height: height - 1)
            let tint = gradient(band, palette.tintColors, on: canvas)
            tint.locations = BarPalette.tintLocations
            let rim = gradient(band, [transparent(palette.center, 0.34), clear,
                                      clear, transparent(palette.left, 0.22)], on: canvas)
            rim.startPoint = CGPoint(x: 0.48, y: solidEdge ? 1 / band.height : 0)
            rim.endPoint = CGPoint(x: 0.48, y: 1)
            rim.locations = [0, 0.21, 0.83, 1]
        }
        let separator = CALayer()
        separator.frame = edge
        canvas.addSublayer(separator)
        if style != .line { softenTop(separator) }
        let seam = gradient(separator.bounds, colors, on: separator)
        seam.opacity = solidEdge ? 1 : 0.93
        // Two off-center glints keep the detail visible beside a display notch.
        let shine = gradient(separator.bounds, [clear, pearl, clear, clear, pearl, clear], on: separator)
        shine.locations = [0, 0.22, 0.43, 0.61, 0.81, 1]
        shine.opacity = 0.65
        if style.decorated {
            let stars = CALayer()
            stars.frame = CGRect(origin: .zero, size: area.size)
            stars.contentsScale = scale
            ThemeArt.populate(stars, art: art, scale: scale, palette: palette, animated: style == .glow)
            canvas.addSublayer(stars)
            artwork = stars
        }
        highlighted = false
        light.opacity = 0
        light.sublayers = nil
        guard style == .glow else { return }
        light.bounds = CGRect(x: 0, y: 0, width: 210, height: height)
        light.anchorPoint = CGPoint(x: 0.5, y: 0)
        canvas.addSublayer(light)
        let bloom = gradient(CGRect(x: 0, y: 0, width: 210, height: solidEdge ? 12 : height * 0.62),
                             [transparent(palette.center, 0.46), transparent(palette.center, 0.125),
                              transparent(palette.center, 0)], on: light)
        bloom.type = .radial
        bloom.startPoint = CGPoint(x: 0.5, y: 0)
        bloom.endPoint = CGPoint(x: 1, y: 1.1)
        bloom.locations = [0, 0.36, 1]
        let spark = gradient(CGRect(x: 72, y: 0, width: 66, height: solidEdge ? 6 : 7),
                             [pearl, clear], on: light)
        spark.type = .radial
        spark.startPoint = CGPoint(x: 0.5, y: 0)
        spark.endPoint = CGPoint(x: 1, y: 1)
        let flare = gradient(CGRect(x: 0, y: 0, width: 210, height: edgeHeight),
                             [clear, pearl, CGColor(gray: 1, alpha: 1), pearl, clear], on: light)
        flare.locations = [0, 0.39, 0.50, 0.61, 1]
        softenTop(flare)
    }

    func highlight(at x: CGFloat?) {
        guard x != nil || highlighted else { return }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        if let x { light.position = CGPoint(x: x, y: barFrame.minY - frame.minY) }
        if highlighted != (x != nil) {
            highlighted = x != nil
            let fade = CABasicAnimation(keyPath: "opacity")
            fade.fromValue = light.presentation()?.opacity ?? light.opacity
            fade.duration = highlighted ? 0.10 : 0.22
            light.opacity = highlighted ? 1 : 0
            light.add(fade, forKey: "visibility")
        }
        CATransaction.commit()
    }
}

@MainActor
final class MenuBarAccent {
    private(set) var windows: [CGDirectDisplayID: AccentWindow] = [:]
    private(set) var palette: BarPalette?
    private(set) var art: BarArt = .starlight
    private(set) var backgroundID: String?
    private(set) var settings = OverlaySettings(ThemeInfo(name: "Default", art: .starlight))
    private var sampledPalette: BarPalette?
    private var asset: AVURLAsset?
    private var sampling: Task<Void, Never>?
    private var monitor: Any?
    var tracksPointer: Bool { monitor != nil }
    private var current: AccentWindow?
    private var suspended = false
    private var frozen = false
    private var reducedPower = false
    var style: BarStyle = .glow {
        didSet { if oldValue != style { refresh() } }
    }

    func load(_ movie: AVURLAsset, theme: ThemeInfo? = nil, sampled: BarPalette? = nil,
              backgroundID: String? = nil) {
        sampling?.cancel()
        sampling = nil
        self.backgroundID = backgroundID
        let original = theme ?? ThemeInfo(name: "Default", art: .starlight)
        settings = backgroundID.map { OverlaySettings.read(for: $0, original: original) } ?? OverlaySettings(original)
        sampledPalette = sampled
        art = settings.art
        palette = settings.palette ?? sampled
        asset = movie
        refresh()
    }

    func update(_ value: OverlaySettings) {
        let rebuild = art != value.art || settings.colors != value.colors
        settings = value
        if rebuild {
            art = value.art
            palette = value.palette ?? sampledPalette
            refresh()
        } else {
            for window in windows.values { window.adjust(opacity: value.opacity, speed: value.speed) }
        }
    }

    func suspend(_ value: Bool, freeze: Bool, lowPower: Bool) {
        guard suspended != value || frozen != freeze || reducedPower != lowPower else { return }
        reducedPower = lowPower
        frozen = freeze
        suspended = value
        refresh()
    }

    func refresh() {
        let workspace = NSWorkspace.shared
        let mode: BarStyle
        if suspended || style == .off || asset == nil { mode = .off }
        else if workspace.accessibilityDisplayShouldIncreaseContrast { mode = .line }
        else if style == .glow && (frozen || reducedPower || workspace.accessibilityDisplayShouldReduceMotion) { mode = .still }
        else { mode = style }

        if mode != .off, let movie = asset, palette == nil && sampling == nil {
            sampling = Task { [weak self] in
                let accents = await BarPalette.sample(movie)
                guard !Task.isCancelled, let self, self.asset === movie else { return }
                self.sampledPalette = accents
                self.palette = self.settings.palette ?? accents
                self.sampling = nil
                self.refresh()
            }
        }

        var old = windows
        windows.removeAll()
        current = nil
        if mode != .off, let palette {
            for screen in NSScreen.screens {
                guard let id = screen.deviceDescription[.init("NSScreenNumber")] as? NSNumber,
                      let rect = Self.barRect(screen.frame, screen.visibleFrame, screen.safeAreaInsets.top)
                else { continue }
                let window = old.removeValue(forKey: id.uint32Value) ?? AccentWindow(rect: rect)
                window.configure(rect: rect, scale: screen.backingScaleFactor, palette: palette, style: mode, art: art)
                window.adjust(opacity: settings.opacity, speed: settings.speed)
                windows[id.uint32Value] = window
                if !window.isVisible { window.orderFrontRegardless() }
            }
        }
        old.values.forEach { $0.close() }
        if mode == .glow && !windows.isEmpty {
            if monitor == nil {
                // Mouse motion only. No event tap, clicks, keyboard, or timer.
                monitor = NSEvent.addGlobalMonitorForEvents(matching: .mouseMoved) { [weak self] _ in
                    self?.move(to: NSEvent.mouseLocation)
                }
            }
            move(to: NSEvent.mouseLocation)
        } else if let monitor {
            NSEvent.removeMonitor(monitor)
            self.monitor = nil
        }
    }

    static func barRect(_ screen: CGRect, _ visible: CGRect, _ safeTop: CGFloat) -> CGRect? {
        let inset = screen.maxY - visible.maxY
        // The camera housing alone can reserve space even when the bar is hidden.
        guard inset > safeTop, inset >= 18, inset <= 64 else { return nil }
        return CGRect(x: screen.minX, y: visible.maxY, width: screen.width, height: inset)
    }

    func move(to point: CGPoint) {
        guard tracksPointer else { return }
        let window = windows.values.first {
            let bounds = $0.barFrame
            return point.y > bounds.minY && point.y <= bounds.maxY &&
                point.x >= bounds.minX && point.x < bounds.maxX
        }
        if current !== window {
            current?.highlight(at: nil)
            current = window
        }
        if let window { window.highlight(at: point.x - window.frame.minX) }
    }

    func stop() {
        asset = nil
        backgroundID = nil
        sampledPalette = nil
        sampling?.cancel()
        sampling = nil
        palette = nil
        refresh()
    }
}
