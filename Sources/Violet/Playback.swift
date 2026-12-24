import AppKit
import AVFoundation

struct Conditions {
    var manual = false
    var sleeping = false
    var displaysAsleep = false
    var inactive = false
    var locked = false
    var onBattery = false
    var lowPower = false
    var pauseOnBattery = false
    var pauseOnLowPower = false

    func reason(visible: Bool) -> String? {
        if manual { return "Paused" }
        if sleeping || displaysAsleep { return "Sleeping" }
        if inactive || locked { return "Session locked" }
        if pauseOnBattery && onBattery { return "On battery" }
        if pauseOnLowPower && lowPower { return "Low Power Mode" }
        if !visible { return "Desktop covered" }
        return nil
    }
}

/// A one-shot deadline in visible playback time. The same clock drives the
/// compositor's time offset, so a pause halfway through a fade holds both frames.
@MainActor
private final class PlaybackDeadline {
    let duration: TimeInterval
    private let action: () -> Void
    private var held: TimeInterval = 0
    private var started: TimeInterval?
    private var timer: Timer?
    var running: Bool { started != nil }
    var elapsed: TimeInterval { held + (started.map { CACurrentMediaTime() - $0 } ?? 0) }

    init(_ duration: TimeInterval, action: @escaping () -> Void) {
        self.duration = duration
        self.action = action
    }

    func run(_ play: Bool) {
        guard play != running else { return }
        if play {
            started = CACurrentMediaTime()
            let timer = Timer(timeInterval: max(0, duration - held), repeats: false) { [weak self] _ in
                MainActor.assumeIsolated { self?.action() }
            }
            self.timer = timer
            RunLoop.main.add(timer, forMode: .common)
        } else {
            held = elapsed
            started = nil
            timer?.invalidate()
            timer = nil
        }
    }

    func fade(_ layer: CALayer, out: Bool = false) {
        let animation = CABasicAnimation(keyPath: "opacity")
        animation.fromValue = out ? 1 : 0
        animation.toValue = out ? 0 : 1
        animation.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
        animation.duration = duration
        animation.timeOffset = min(elapsed, duration)
        animation.speed = running ? 1 : 0
        animation.fillMode = .both
        animation.isRemovedOnCompletion = false
        layer.add(animation, forKey: "groupFade")
    }
}

@MainActor
private final class MovieLoop {
    let player = AVQueuePlayer()
    let accent = MenuBarAccent()
    private(set) var looper: AVPlayerLooper?
    private var observation: NSKeyValueObservation?

    init() {
        player.isMuted = true
        player.allowsExternalPlayback = false
        player.preventsDisplaySleepDuringVideoPlayback = false
        player.audiovisualBackgroundPlaybackPolicy = .continuesIfPossible
    }

    func load(_ asset: AVURLAsset, failed: @escaping (String) -> Void) {
        stop()
        let loop = AVPlayerLooper(player: player, templateItem: AVPlayerItem(asset: asset))
        looper = loop
        observation = loop.observe(\.status, options: [.initial, .new]) { [weak self] loop, _ in
            DispatchQueue.main.async {
                guard let self, self.looper === loop, loop.status == .failed else { return }
                failed(loop.error?.localizedDescription ?? "Could not loop video")
            }
        }
    }

    func run(_ play: Bool) {
        if !play {
            if player.rate != 0 || player.timeControlStatus != .paused { player.pause() }
        } else if player.timeControlStatus == .paused {
            player.play()
        }
    }

    func stop() {
        observation = nil
        player.pause()
        looper?.disableLooping()
        looper = nil
        player.removeAllItems()
    }
}

@MainActor
final class Playback {
    private var current = MovieLoop()
    private var incoming: MovieLoop?
    var player: AVQueuePlayer { current.player }
    var accent: MenuBarAccent { current.accent }
    var looper: AVPlayerLooper? { current.looper }
    private(set) var desktops: [CGDirectDisplayID: Desktop] = [:]
    private var failure: NSObjectProtocol?
    var onError: ((String) -> Void)?
    private var deadline: PlaybackDeadline?
    private var startFade: (() -> Void)?
    private var completion: ((Bool) -> Void)?
    private var fading: Bool { incoming != nil && startFade == nil }

    var conditions = Conditions() {
        didSet {
            applyConditions(to: accent)
            if let incoming { applyConditions(to: incoming.accent) }
            update()
            applyFade()
        }
    }

    private func applyConditions(to accent: MenuBarAccent) {
        let hidden = conditions.locked || conditions.inactive || conditions.sleeping || conditions.displaysAsleep
        accent.suspend(hidden, freeze: conditions.reason(visible: true) != nil, lowPower: conditions.lowPower)
    }

    #if VALIDATE
    // Only the diagnostics build can simulate an exposed desktop.
    var simulateVisibility = false
    #endif

    var pauseReason: String? {
        #if VALIDATE
        if simulateVisibility { return conditions.reason(visible: !desktops.isEmpty) }
        #endif
        return conditions.reason(visible: desktops.values.contains {
            $0.isOnActiveSpace && $0.occlusionState.contains(.visible)
        })
    }

    init() {
        failure = NotificationCenter.default.addObserver(
            forName: .AVPlayerItemFailedToPlayToEndTime, object: nil, queue: .main
        ) { [weak self] note in
            MainActor.assumeIsolated {
                guard let self, let item = note.object as? AVPlayerItem else { return }
                if self.incoming?.player.items().contains(item) == true { self.finish(false) }
                else if self.player.items().contains(item) {
                    self.onError?(item.error?.localizedDescription ?? "Playback interrupted")
                }
            }
        }
    }

    func load(_ asset: AVURLAsset, theme: ThemeInfo? = nil, backgroundID: String? = nil) {
        cancelRotation()
        current.load(asset) { [weak self] message in self?.onError?(message) }
        accent.load(asset, theme: theme, backgroundID: backgroundID)
        syncScreens()
    }

    func schedule(after seconds: TimeInterval, action: @escaping () -> Void) {
        deadline?.run(false)
        deadline = PlaybackDeadline(seconds) { [weak self] in
            // Consume the deadline before starting asynchronous preparation. A
            // pause/resume during that work must not trigger a second advance.
            self?.deadline = nil
            action()
        }
        deadline?.run(pauseReason == nil)
    }

    func blend(to asset: AVURLAsset, theme: ThemeInfo, sampled: BarPalette?, backgroundID: String? = nil,
               completion: @escaping (Bool) -> Void) {
        cancelRotation()
        let next = MovieLoop()
        incoming = next
        self.completion = completion
        next.load(asset) { [weak self, weak next] message in
            guard let self, let next else { return }
            if self.incoming === next { self.finish(false) }
            else if self.current === next { self.onError?(message) }
        }
        // A damaged file must never replace the running wallpaper with black.
        schedule(after: 10) { [weak self] in self?.finish(false) }
        startFade = { [weak self, weak next] in
            guard let self, let next else { return }
            self.startFade = nil
            next.accent.style = self.accent.style
            self.applyConditions(to: next.accent)
            next.accent.load(asset, theme: theme, sampled: sampled, backgroundID: backgroundID)
            let seconds = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion ? 0.25 : 2.0
            self.schedule(after: seconds) { [weak self] in self?.finish(true) }
            self.applyFade()
        }
        for desktop in desktops.values { prepare(desktop, next) }
        update()
    }

    private func prepare(_ desktop: Desktop, _ next: MovieLoop) {
        desktop.prepare(next.player) { [weak self] in
            self?.beginIfReady()
            self?.applyFade()
        }
    }

    private func beginIfReady() {
        guard let startFade, pauseReason == nil, !desktops.isEmpty,
              desktops.values.allSatisfy({ $0.incoming?.isReadyForDisplay == true }) else { return }
        startFade()
    }

    private func applyFade() {
        guard fading, let incoming, let deadline else { return }
        // Only fade the upper movie. The opaque lower layer prevents a brightness dip.
        for desktop in desktops.values {
            if let layer = desktop.incoming, layer.isReadyForDisplay { deadline.fade(layer) }
        }
        for window in accent.windows.values {
            if let layer = window.contentView?.layer { deadline.fade(layer, out: true) }
        }
        for window in incoming.accent.windows.values {
            if let layer = window.contentView?.layer { deadline.fade(layer) }
        }
    }

    private func finish(_ commit: Bool) {
        deadline?.run(false)
        deadline = nil
        startFade = nil
        let done = completion
        completion = nil
        guard let next = incoming else { return }
        incoming = nil
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for desktop in desktops.values {
            desktop.finishBlend(commit: commit)
            desktop.video.opacity = 1
            desktop.video.removeAnimation(forKey: "groupFade")
        }
        let retired = commit ? current : next
        if commit { current = next }
        for window in accent.windows.values {
            window.contentView?.layer?.removeAnimation(forKey: "groupFade")
        }
        retired.accent.stop()
        retired.stop()
        CATransaction.commit()
        done?(commit)
    }

    func cancelRotation() {
        completion = nil
        finish(false)
    }

    func updateOverlay(_ settings: OverlaySettings, for id: String) {
        if accent.backgroundID == id { accent.update(settings) }
        if incoming?.accent.backgroundID == id { incoming?.accent.update(settings) }
        // A palette change may have created new windows during the blend.
        applyFade()
    }

    func setStyle(_ style: BarStyle) {
        accent.style = style
        incoming?.accent.style = style
        applyFade()
    }

    func refreshAccents() {
        accent.refresh()
        incoming?.accent.refresh()
        applyFade()
    }

    func syncScreens() {
        guard looper != nil else { return }
        var previous = desktops
        desktops.removeAll()
        for screen in NSScreen.screens {
            guard let number = screen.deviceDescription[.init("NSScreenNumber")] as? NSNumber else { continue }
            let id = number.uint32Value
            if let existing = previous.removeValue(forKey: id) {
                existing.fit(screen)
                desktops[id] = existing
            } else {
                let desktop = Desktop(screen: screen, player: player)
                desktops[id] = desktop
                if let incoming { prepare(desktop, incoming) }
            }
        }
        previous.values.forEach { $0.retire() }
        refreshAccents()
        update()
    }

    func update() {
        guard looper != nil else { return }
        let play = pauseReason == nil
        current.run(play)
        incoming?.run(play)
        if let deadline, deadline.running != play {
            deadline.run(play)
            applyFade()
        }
        beginIfReady()
    }

    func stop() {
        cancelRotation()
        accent.stop()
        current.stop()
        desktops.values.forEach { $0.retire() }
        desktops.removeAll()
    }
}
