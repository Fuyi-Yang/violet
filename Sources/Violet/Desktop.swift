import AppKit
import AVFoundation

@MainActor
final class Desktop: NSWindow {
    private let canvas = CALayer()
    private(set) var video = AVPlayerLayer()
    private(set) var incoming: AVPlayerLayer?
    private var readiness: NSKeyValueObservation?
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }

    init(screen: NSScreen, player: AVPlayer) {
        let rect = NSRect(origin: .zero, size: screen.frame.size)
        super.init(contentRect: screen.frame, styleMask: .borderless, backing: .buffered,
                   defer: false)
        isReleasedWhenClosed = false
        level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopIconWindow)) - 1)
        collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenNone]
        ignoresMouseEvents = true
        hasShadow = false
        isMovable = false
        canHide = false
        isExcludedFromWindowsMenu = true
        animationBehavior = .none
        tabbingMode = .disallowed
        isOpaque = true
        backgroundColor = .black
        let host = NSView(frame: rect)
        host.layer = canvas
        host.wantsLayer = true
        contentView = host
        attach(video, to: player)
        fit(screen)
        orderFrontRegardless()
    }

    private func attach(_ layer: AVPlayerLayer, to player: AVPlayer) {
        layer.frame = canvas.bounds
        layer.autoresizingMask = [.layerWidthSizable, .layerHeightSizable]
        layer.contentsScale = canvas.contentsScale
        layer.videoGravity = .resizeAspectFill
        layer.player = player
        canvas.addSublayer(layer)
    }

    func prepare(_ player: AVPlayer, ready: @escaping @MainActor () -> Void) {
        let layer = AVPlayerLayer()
        incoming = layer
        layer.opacity = 0
        attach(layer, to: player)
        readiness = layer.observe(\.isReadyForDisplay, options: [.initial, .new]) { _, change in
            if change.newValue == true { DispatchQueue.main.async { ready() } }
        }
    }

    func finishBlend(commit: Bool) {
        guard let incoming else { return }
        readiness = nil
        let retired = commit ? video : incoming
        if commit { video = incoming }
        self.incoming = nil
        retired.removeFromSuperlayer()
        retired.player = nil
    }

    func fit(_ screen: NSScreen) {
        setFrame(screen.frame, display: true)
        canvas.contentsScale = screen.backingScaleFactor
        video.contentsScale = screen.backingScaleFactor
        incoming?.contentsScale = screen.backingScaleFactor
    }

    func retire() {
        finishBlend(commit: false)
        video.player = nil
        close()
    }
}
