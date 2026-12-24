import AppKit
import AVFoundation
import VideoToolbox

@MainActor
func runValidation(_ app: App, _ asset: AVURLAsset) {
    setbuf(stdout, nil)
    Task {
        let engine = app.playback
        if ProcessInfo.processInfo.environment["VIOLET_SIMULATE"] == "1" {
            print("Simulating an active session with an exposed desktop. Initial state:", engine.pauseReason ?? "playing")
            engine.simulateVisibility = true
            engine.conditions = Conditions()
        } else if engine.conditions.locked || engine.conditions.inactive {
            print("Live validation needs an unlocked desktop. Use make simulate for a simulated session.")
            engine.stop()
            exit(2)
        }
        let player = engine.player
        let clock = ProcessInfo.processInfo
        let workspace = NSWorkspace.shared.notificationCenter
        @MainActor func report(_ label: String) {
            print(label, engine.pauseReason ?? "eligible", "rate", player.rate,
                  "time", player.currentTime().seconds, "loops", engine.looper?.loopCount ?? -1)
            for output in engine.desktops.values {
                print("  ", output.frame, "active", output.isOnActiveSpace,
                      "visible", output.occlusionState.contains(.visible),
                      "ready", output.video.isReadyForDisplay, "videoRect", output.video.videoRect)
            }
        }
        var failures = 0
        func check(_ result: Bool, _ message: String) {
            if !result { failures += 1 }
            print(result ? "PASS" : "FAIL", message)
        }
        let coast = Background.bundled[0], mist = Background.bundled[1]
        var night = OverlaySettings(coast.info)
        night.art = .snow
        night.colors = ["5C4DA7", "FFBA85", "497BFF"]
        night.opacity = 0.45
        night.speed = 0.75
        var forest = OverlaySettings(mist.info)
        forest.opacity = 0.6
        forest.speed = 1.5
        if CommandLine.arguments.contains("--restore") {
            check(app.current?.id == coast.id && engine.accent.settings == night &&
                  OverlaySettings.read(for: mist.id, original: mist.info) == forest,
                  "Relaunch restores two independent overlays")
            app.applyOverlay(OverlaySettings(coast.info), to: coast)
            check(engine.accent.art == .tides && engine.accent.settings == OverlaySettings(coast.info) &&
                  OverlaySettings.read(for: mist.id, original: mist.info) == forest,
                  "Reset restores only the selected wallpaper")
            engine.stop()
            exit(failures == 0 ? 0 : 1)
        }
        do {
            let videos = try await asset.loadTracks(withMediaType: .video)
            let track = videos[0]
            let (size, rate, formats) = try await track.load(.naturalSize, .nominalFrameRate, .formatDescriptions)
            let duration = try await asset.load(.duration).seconds
            let audio = try await asset.loadTracks(withMediaType: .audio)
            print("Video", size, rate, duration, "audio tracks", audio.count,
                  "H264", formats[0].mediaSubType == .h264,
                  "hardware capable", VTIsHardwareDecodeSupported(formats[0].mediaSubType.rawValue))
            print("On battery", engine.conditions.onBattery, "Low power", engine.conditions.lowPower)
            try await Task.sleep(for: .seconds(2))
            report("Started")
            let menu = app.status.menu!
            app.menuNeedsUpdate(menu)
            print("Menu", menu.items.map { $0.title })
            check(app.status.button?.image != nil && menu.item(withTitle: "Pause")?.isEnabled == true,
                  "Status icon and menu")
            check(engine.desktops.values.allSatisfy {
                $0.video.videoGravity == .resizeAspectFill && $0.ignoresMouseEvents && !$0.canBecomeKey
                    && $0.level.rawValue < Int(CGWindowLevelForKey(.desktopIconWindow))
                    && $0.level.rawValue > Int(CGWindowLevelForKey(.desktopWindow))
            }, "Geometry mode, mouse passthrough and level")
            check(player.rate == 1 && engine.desktops.count == NSScreen.screens.count &&
                  engine.desktops.values.allSatisfy { $0.video.isReadyForDisplay }, "Every layer ready")
            let accent = engine.accent
            check(app.current?.id == "ember-coast" && accent.art == .tides,
                  "Ember Coast starts with the Tides overlay")
            let customize = menu.indexOfItem(withTitle: "Customize Overlay…")
            if customize >= 0 { menu.performActionForItem(at: customize) }
            try await Task.sleep(for: .milliseconds(400))
            check(app.overlayEditor.window?.isVisible == true, "Open overlay editor from menu")
            if let view = app.overlayEditor.window?.contentView, CommandLine.arguments.contains("--snapshot"),
               let image = view.bitmapImageRepForCachingDisplay(in: view.bounds) {
                view.cacheDisplay(in: view.bounds, to: image)
                let path = FileManager.default.temporaryDirectory.appendingPathComponent("Overlay.png")
                try image.representation(using: .png, properties: [:])?.write(to: path)
                print("Editor snapshot", path.path)
            }
            app.overlayEditor.window?.close()
            app.applyOverlay(night, to: coast)
            check(accent.settings == night && accent.art == .snow && player.rate == 1 &&
                  !accent.windows.isEmpty && accent.windows.values.allSatisfy { window in
                      let art = window.contentView?.layer?.sublayers?.first { $0.name == "art.snow" }
                      return abs(window.alphaValue - night.opacity) < 0.01 &&
                          (NSWorkspace.shared.accessibilityDisplayShouldIncreaseContrast || art?.speed == 0.75)
                  }, "Custom artwork, speed and opacity preserve video rate across displays")
            app.applyOverlay(OverlaySettings(coast.info), to: coast)
            // The detailed animation checks exercise Starlight on the first public movie.
            accent.load(asset, theme: ThemeInfo(name: "Starlight test", art: .starlight))
            try await Task.sleep(for: .milliseconds(500))
            let styles = menu.item(withTitle: "Menu Bar Style")?.submenu
            let screens = NSScreen.screens
            let frames = screens.compactMap { MenuBarAccent.barRect($0.frame, $0.visibleFrame, $0.safeAreaInsets.top) }
            check(accent.palette != nil && !frames.isEmpty && frames.count == accent.windows.count &&
                  accent.windows.values.allSatisfy {
                      print("Bar", $0.frame, "level", $0.level.rawValue, "visible", $0.isVisible)
                      return frames.contains($0.barFrame) && $0.frame.maxY == $0.barFrame.maxY && $0.isVisible && $0.ignoresMouseEvents &&
                          !$0.canBecomeKey && !$0.canBecomeMain && $0.level.rawValue < NSWindow.Level.popUpMenu.rawValue
                  }, "Per-display menu geometry, click-through and focus")
            let screen = CGRect(x: -1512, y: -982, width: 1512, height: 982)
            check(MenuBarAccent.barRect(screen, screen, 0) == nil &&
                  MenuBarAccent.barRect(screen, screen.insetBy(dx: 0, dy: 32), 32) == nil,
                  "Hidden bar including notch-only inset")
            let motionAllowed = !ProcessInfo.processInfo.isLowPowerModeEnabled &&
                !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion &&
                !NSWorkspace.shared.accessibilityDisplayShouldIncreaseContrast
            check(accent.tracksPointer == motionAllowed, "Pointer monitor and accessibility settings")
            for bar in accent.windows.values where motionAllowed {
                accent.move(to: CGPoint(x: bar.frame.midX, y: bar.frame.maxY))
                check(bar.highlighted && accent.windows.values.filter { $0.highlighted }.count == 1,
                      "Pointer highlight at display top")
            }
            accent.move(to: CGPoint(x: screen.minX, y: screen.midY))
            check(accent.windows.values.allSatisfy { !$0.highlighted }, "Highlight clears outside bar")
            for bar in accent.windows.values where motionAllowed {
                accent.move(to: CGPoint(x: bar.frame.midX, y: bar.frame.minY + 6))
                check(!bar.highlighted, "Decorations ignore hovering below the bar")
            }
            @MainActor func descendants(_ layer: CALayer) -> [CALayer] {
                (layer.sublayers ?? []).flatMap { [$0] + descendants($0) }
            }
            for style in [BarStyle.line, .tint, .still, .off, .glow] {
                if let styles, let index = styles.items.firstIndex(where: { $0.title == style.title }) {
                    styles.performActionForItem(at: index)
                }
                let decorations = style.decorated && !NSWorkspace.shared.accessibilityDisplayShouldIncreaseContrast
                let moving = motionAllowed && style == .glow
                check(accent.windows.values.allSatisfy { window in
                    let layers = descendants(window.contentView!.layer!)
                    let keys = Set(layers.flatMap { $0.animationKeys() ?? [] })
                    let motionKeys: Set<String> = ["position.x", "transform.scale.y", "transform.scale.x", "transform.rotation.z", "transform.rotation.y", "position", "opacity", "twinkle"]
                    let correct = moving ? motionKeys.isSubset(of: keys) : motionKeys.isDisjoint(with: keys)
                    return correct && window.frame.height == window.barFrame.height + (decorations ? Starlight.drop : 0)
                }, "Artwork and animation " + style.title)
                check(accent.tracksPointer == (motionAllowed && style == .glow) && accent.style == style &&
                      UserDefaults.standard.string(forKey: "barStyle") == style.rawValue &&
                      accent.windows.count == (style == .off ? 0 : frames.count), "Style switch and persistence " + style.title)
            }
            engine.conditions.lowPower = true
            check(!accent.tracksPointer && player.rate == 1, "Low Power Mode freezes decorative motion without forcing video pause")
            app.events.power()
            if motionAllowed {
                for bar in accent.windows.values {
                    let layers = descendants(bar.contentView!.layer!)
                    let pendulums = layers.filter { $0.name == "pendulum" }
                    let bells = layers.filter { $0.name == "bell" }
                    let cords = layers.filter { $0.name == "elastic" }
                    let strands = layers.filter { $0.name == "ribbon" }
                    let stars = layers.filter { $0.name == "freeStar" }
                    let heights = Set(stars.map { $0.position.y })
                    let sections = Set(stars.map { Int(8 * $0.position.x / bar.frame.width) })
                    print("Floating stars", stars.count, "on", bar.frame.width, "points at", heights.count, "heights")
                    check(stars.count >= Int(bar.frame.width / 30) && sections.count == 8 &&
                          heights.count >= 6 && heights.allSatisfy { (-14 ... -2).contains($0) } &&
                          stars.allSatisfy { star in
                              guard let fade = star.animation(forKey: "opacity") as? CAKeyframeAnimation else { return false }
                              return (8...15).contains(fade.duration)
                          }, "Slow floating stars cover the full width at varied depths below the seam")
                    let motifs = Celestial.Motif.allCases.map { motif in layers.filter { $0.name == motif.rawValue } }
                    let groups = [pendulums, bells, cords] + motifs
                    let hangers = (pendulums + bells + cords).sorted { $0.position.x < $1.position.x }
                    let glyphs = hangers.compactMap { $0.sublayers?.first }
                    check(groups.joined().count == 11 && groups.allSatisfy { (1...2).contains($0.count) } &&
                          motifs.joined().allSatisfy { motif in
                              let parts = descendants(motif)
                              let floats = motif.name == "constellation" || motif.name == "dipper"
                              return parts.contains { $0.name == "tether" } == !floats &&
                                  ([motif] + parts).contains { $0.animationKeys() != nil }
                          }, "Eleven ornaments, only constellations float, each design at most twice")
                    let zigzags = layers.filter { $0.name == "constellation" }
                    let dippers = layers.filter { $0.name == "dipper" }
                    check(zigzags.count == 1 && dippers.count == 1 && zigzags[0].position.x < dippers[0].position.x,
                          "One zigzag on the left and one Big Dipper on the right")
                    check(glyphs.compactMap(\.name) == ["snowflake", "star", "snowflake", "star", "snowflake", "star"] &&
                          glyphs.allSatisfy { $0.opacity == 1 && $0.animation(forKey: "opacity") == nil },
                          "Three alternating pairs of always-visible snowflakes and stars")
                    // Each star must outrun even the fastest leftward parent movement.
                    check(strands.count == 2 && strands.allSatisfy { strand in
                        guard let drift = strand.animation(forKey: "position.x") as? CAKeyframeAnimation,
                              let samples = drift.values as? [NSNumber] else { return false }
                        let xs = samples.map { $0.doubleValue }
                        let minSpeed = zip(xs, xs.dropFirst()).map { $1-$0 }.min()! * Double(xs.count-1) / drift.duration
                        return strand.sublayers?.allSatisfy { star in
                            guard let path = star.animation(forKey: "position") as? CAKeyframeAnimation,
                                  let points = path.values as? [NSValue],
                                  let fade = star.animation(forKey: "opacity") as? CAKeyframeAnimation,
                                  let brightness = fade.values as? [NSNumber] else { return false }
                            let levels = brightness.map { $0.doubleValue }
                            let x = points.map { $0.pointValue.x }
                            let speed = zip(x, x.dropFirst()).map { $1-$0 }.min()! * Double(x.count-1) / path.duration
                            return x.count == 241 && abs(x.first! - strand.bounds.minX) <= 1 &&
                                abs(x.last! - strand.bounds.maxX) <= 1 && speed + minSpeed > 0 &&
                                path.timeOffset == fade.timeOffset && path.duration == fade.duration &&
                                levels.first == 0 && levels.last == 0
                        } == true
                    }, "Travelers cover both ribbons rightward even during leftward sway, resetting invisibly")
                    let jewels = strands.flatMap { $0.sublayers ?? [] }
                    try await Task.sleep(for: .milliseconds(150))
                    let knots = bells.map { $0.sublayers?.first?.presentation()?.position.x ?? 0 }
                    let fixed = cords.compactMap { $0.sublayers?.first?.presentation()?.position }
                    let curves = strands.compactMap { $0.presentation() }.map { ($0.position.x, $0.transform.m22) }
                    let lights = jewels.compactMap { $0.presentation() }.map { ($0.position, $0.opacity) }
                    try await Task.sleep(for: .milliseconds(630))
                    let aligned = zip(bells, knots).filter { layer, before in
                        guard let pieces = layer.sublayers, pieces.count == 3,
                              let jewel = pieces.first?.presentation() else { return false }
                        let offset = abs(jewel.position.x - layer.position.x)
                        return offset <= 3.21 && abs(jewel.position.x - before) > 0.005 &&
                            pieces.dropFirst().allSatisfy { half in
                                guard let now = half.presentation() else { return false }
                                let tip = now.position.x + (layer.position.x - now.position.x) * now.transform.m11
                                return abs(jewel.position.x - tip) < 0.10
                            }
                    }
                    check(!aligned.isEmpty, "Bell minimum shifts slightly with the star attached")
                    let still = zip(cords, fixed).filter { layer, before in
                        guard let jewel = layer.sublayers?.first?.presentation() else { return false }
                        return layer.animationKeys() == nil && jewel.position == before &&
                            jewel.position.x == layer.position.x && jewel.opacity == 1
                    }
                    check(still.count == cords.count, "Elastic cords stay fixed with visible jewels at center")
                    print("Live hangers", pendulums.count, "pendulums,", aligned.count, "/", bells.count,
                          "moving bell minima,", still.count, "/", cords.count, "fixed blinkers")
                    let moving = zip(strands, curves).filter { layer, before in
                        guard let now = layer.presentation() else { return false }
                        return abs(now.position.x - before.0) > 0.1 && abs(now.transform.m22 - before.1) > 0.001
                    }.count
                    let blinking = zip(jewels, lights).filter { layer, before in
                        guard let now = layer.presentation() else { return false }
                        return abs(now.position.x - before.0.x) > 0.1 && abs(now.opacity - before.1) > 0.01
                    }.count
                    print("Live motion", bar.frame.width, "curves", moving, "/", strands.count,
                          "stars", blinking, "/", jewels.count)
                    check(moving > 0 && blinking > 1, "Live curve translation and amplitude plus star travel and blinking")
                }
            }
            let artwork = accent.windows.values.flatMap { descendants($0.contentView!.layer!) }
            // Two snapshots can straddle a turning point at the same angle.
            // Measure both sides of every swing over the full playback run.
            let pendulums = artwork.filter { $0.name == "pendulum" }
            var leftSwing = pendulums.map { _ in CGFloat.zero }
            var rightSwing = leftSwing
            var fixedPins = true
            let flashes = artwork.filter { $0.name == "flash" }
            let glints = artwork.filter { $0.name == "dipperGlint" }
            var litNodes = glints.map { _ in Set<NSValue>() }
            let stars = artwork.filter { $0.name == "freeStar" }
            var dimmest = stars.map { _ in Float(1) }
            var brightest = stars.map { _ in Float(0) }
            var fewestVisible = stars.count
            var low = flashes.map { _ in Float(1) }
            var high = flashes.map { _ in Float(0) }
            var lit = true
            let flowers = artwork.filter { $0.name == "blossom" }
            var excursions = flowers.map { _ in CGRect.null }
            var attached = true
            let spindles = artwork.filter { $0.name == "spindle" }
            var lastAngles = [CGFloat?](repeating: nil, count: spindles.count)
            var rotations = spindles.map { _ in CGFloat.zero }
            var forwardOnly = true
            let meteorLayers = artwork
                .filter { $0.name == "meteor" }
            let heads = meteorLayers.compactMap { $0.sublayers?.first { $0.name == "head" } }
            check(heads.count == (motionAllowed ? 4 * frames.count : 0) &&
                  heads.allSatisfy { $0.animation(forKey: "position")?.duration == 16 },
                  "Four shooting star paths repeat every 16 seconds per active display")
            var inFlight = heads.map { ($0.presentation()?.opacity ?? 0) > 0.5 }
            var observed = heads.map { _ in [Double]() }
            var orientations = heads.map { _ in [Double]() }
            var steady = true
            let speedsMatch = heads.enumerated().allSatisfy { index, head in
                guard let path = head.animation(forKey: "position") as? CAKeyframeAnimation,
                      let times = path.keyTimes, times.count == 4 else { return false }
                let seconds = (times[2].doubleValue - times[1].doubleValue) * path.duration
                return abs(seconds * 0.90 - [0.92, 0.76, 1.04, 0.84][index % 4]) < 0.001
            }
            if motionAllowed { check(speedsMatch, "All four flight speeds reduced by ten percent") }
            let directions = heads.compactMap { head -> Int? in
                guard let group = head.superlayer, let field = group.superlayer,
                      let path = head.animation(forKey: "position") as? CAKeyframeAnimation,
                      let points = path.values as? [NSValue], let first = points.first, let last = points.last else { return nil }
                let from = group.convert(first.pointValue, to: field)
                let to = group.convert(last.pointValue, to: field)
                guard abs(from.y) < 0.01, abs(to.y - field.bounds.maxY) < 0.01, from.x != to.x else { return nil }
                return to.x > from.x ? 1 : -1
            }
            check(directions == Array(repeating: [1, -1, 1, -1], count: motionAllowed ? frames.count : 0).flatMap { $0 },
                  "Shooting stars alternate up-right and up-left from separator to screen top")
            let trails = heads.map { $0.superlayer?.sublayers?.first { $0.name == "trail" } }
            var flights = heads.map { _ in 0 }
            var tails = heads.map { _ in 0 }
            var cleared = heads.map { _ in false }
            let start = clock.systemUptime
            let initial = player.currentTime().seconds
            var previous = engine.looper?.loopCount ?? 0
            var stalls = 0
            var notReady = 0
            let first = previous
            // Test-only samples spanning three complete queue transitions.
            while clock.systemUptime - start < duration * 3 {
                try await Task.sleep(for: .milliseconds(25))
                for (i, pin) in pendulums.enumerated() {
                    guard let now = pin.presentation() else { continue }
                    fixedPins = fixedPins && now.position == pin.position
                    leftSwing[i] = min(leftSwing[i], now.transform.m12)
                    rightSwing[i] = max(rightSwing[i], now.transform.m12)
                }
                for (i, glint) in glints.enumerated() {
                    if let now = glint.presentation(), now.opacity > 0.85 {
                        litNodes[i].insert(NSValue(point: now.position))
                    }
                }
                var visible = 0
                for (i, star) in stars.enumerated() {
                    guard let value = star.presentation()?.opacity else { continue }
                    if value > 0.25 { visible += 1 }
                    dimmest[i] = min(dimmest[i], value)
                    brightest[i] = max(brightest[i], value)
                }
                fewestVisible = min(fewestVisible, visible)
                for (i, spindle) in spindles.enumerated() {
                    guard let matrix = spindle.presentation()?.transform else { continue }
                    let angle = atan2(matrix.m31, matrix.m11)
                    if let last = lastAngles[i] {
                        // Unwrap the signed angle at ±π, including across repeats.
                        let delta = atan2(sin(angle - last), cos(angle - last))
                        forwardOnly = forwardOnly && delta >= -0.0001
                        rotations[i] += delta / (2 * .pi)
                    }
                    lastAngles[i] = angle
                }
                for (i, flash) in flashes.enumerated() {
                    guard let glow = flash.presentation() else { lit = false; continue }
                    lit = lit && glow.superlayer?.opacity == 1
                    low[i] = min(low[i], glow.opacity)
                    high[i] = max(high[i], glow.opacity)
                }
                for (i, flower) in flowers.enumerated() {
                    guard let current = flower.presentation(),
                          let stem = current.sublayers?.first(where: { $0.name == "tether" }),
                          let body = current.sublayers?.first(where: { $0.name == "charm" }) else {
                        attached = false
                        continue
                    }
                    attached = attached && stem.position == .zero &&
                        abs(stem.bounds.height * stem.transform.m22 + body.position.y) < 0.1
                    let point = body.position.applying(CATransform3DGetAffineTransform(current.transform))
                    excursions[i] = excursions[i].union(CGRect(origin: point, size: .zero))
                }
                for (i, meteor) in heads.enumerated() {
                    guard let tip = meteor.presentation() else { continue }
                    let visible = tip.opacity > 0.5
                    if visible {
                        let angle = Double(atan2(tip.transform.m12, tip.transform.m11))
                        if !inFlight[i] {
                            observed[i].append(clock.systemUptime - start)
                            orientations[i].append(angle)
                        } else if let first = orientations[i].last {
                            steady = steady && abs(angle - first) < 0.001
                        }
                    }
                    inFlight[i] = visible
                    guard let event = meteor.superlayer, let streak = trails[i]?.presentation() else { continue }
                    let run = event.bounds.width - 16
                    let progress = tip.position.y / event.bounds.height
                    if tip.opacity > 0.1 && progress > 0 && progress < 1 &&
                        abs((tip.position.x - 8) / run - progress) < 0.02 &&
                        abs(streak.bounds.width - tip.position.x) < 3 {
                        flights[i] += 1
                    }
                    if flights[i] > 0 && tip.opacity < 0.01 && progress > 0.99 {
                        if streak.opacity > 0.1 { tails[i] += 1 }
                        if tails[i] > 0 && streak.opacity == 0 { cleared[i] = true }
                    }
                }
                if player.timeControlStatus != .playing { stalls += 1 }
                if engine.desktops.values.contains(where: { !$0.video.isReadyForDisplay }) { notReady += 1 }
                let loops = engine.looper?.loopCount ?? 0
                if loops != previous {
                    report("Boundary at \(clock.systemUptime - start)")
                    previous = loops
                }
            }
            if motionAllowed {
                print("Swing extrema", leftSwing, rightSwing)
                check(fixedPins && pendulums.count == 2 * frames.count &&
                      leftSwing.allSatisfy { $0 < -0.15 } && rightSwing.allSatisfy { $0 > 0.15 },
                      "Every thread swings both ways around a fixed top pin")
                check(glints.count == frames.count && litNodes.allSatisfy { $0.count == 7 },
                      "The Big Dipper glint visits seven distinct stars on every display")
                print("Minimum visible floating stars", fewestVisible, "of", stars.count)
                check(fewestVisible > stars.count / 2 && dimmest.allSatisfy { $0 < 0.02 } &&
                      brightest.allSatisfy { $0 > 0.8 }, "Floating stars fade fully and return at staggered intervals")
                print("Prism revolutions", rotations)
                check(forwardOnly && spindles.count == frames.count && rotations.allSatisfy { $0 > 3.6 && $0 < 3.9 },
                      "Crystals complete three full turns without reversing on either side or at the loop")
                check(lit && flashes.count == 6 * frames.count && low.allSatisfy { $0 < 0.01 } &&
                      high.allSatisfy { $0 > 0.96 }, "All white flashes rise and recede over fully visible glyphs")
                check(attached && flowers.count == frames.count &&
                      excursions.allSatisfy { $0.width > 20 && $0.height > 3 },
                      "Flowers move horizontally and vertically while joined to their stems")
                let intervals = stride(from: 0, to: observed.count, by: 4).map { i in
                    let times = observed[i...].prefix(4).flatMap { $0 }.sorted()
                    return zip(times, times.dropFirst()).map { $1 - $0 }
                }
                print("Shooting star intervals in seconds", intervals)
                check(steady && orientations.allSatisfy { Set($0).count >= 2 },
                      "Every shooting star changes tilt between passes and holds it in flight")
                check(intervals.count == frames.count && intervals.allSatisfy { gaps in
                    gaps.count >= 7 && gaps.allSatisfy { abs($0 - 4) < 0.15 }
                }, "Shooting stars launch four seconds apart across repeated cycles on every display")
                print("Meteor flight samples", flights, "trail-only samples", tails, "cleared", cleared)
                check(flights.allSatisfy { $0 > 3 } && tails.allSatisfy { $0 > 3 } && cleared.allSatisfy { $0 },
                      "Every shooting star follows its straight path and leaves a fading trail")
            }
            let elapsed = clock.systemUptime - start
            let drift = Double(previous-first) * duration + player.currentTime().seconds - initial - elapsed
            print("Wall seconds", elapsed, "drift", drift, "non-playing samples", stalls, "unready", notReady)
            check(previous-first == 3 && abs(drift) < 0.10 && stalls == 0 && notReady == 0, "Loop continuity")
            workspace.post(name: NSWorkspace.screensDidSleepNotification, object: nil)
            try await Task.sleep(for: .milliseconds(300))
            check(accent.windows.isEmpty && !accent.tracksPointer, "No tint or pointer monitor while displays sleep")
            let held = player.currentTime().seconds
            try await Task.sleep(for: .milliseconds(600))
            check(player.rate == 0 && abs(player.currentTime().seconds - held) < 0.02, "Simulated display sleep holds frame")
            app.events.change(Notification(name: Events.lock))
            workspace.post(name: NSWorkspace.screensDidWakeNotification, object: nil)
            check(player.rate == 0, "Wake while locked")
            app.events.change(Notification(name: Events.unlock))
            try await Task.sleep(for: .milliseconds(500))
            check(player.rate == 1 && player.currentTime().seconds > held && accent.windows.count == frames.count, "Unlock resumes and restores accents")
            app.toggle()
            workspace.post(name: NSWorkspace.willSleepNotification, object: nil)
            workspace.post(name: NSWorkspace.didWakeNotification, object: nil)
            check(player.rate == 0, "Manual pause survives sleep and wake")
            app.toggle()
            engine.conditions.pauseOnBattery = true
            engine.conditions.onBattery = true
            check(player.rate == 0, "Battery gate")
            engine.conditions.pauseOnLowPower = true
            engine.conditions.lowPower = true
            engine.conditions.onBattery = false
            check(player.rate == 0, "Low Power Mode gate")
            engine.conditions.lowPower = false
            try await Task.sleep(for: .milliseconds(400))
            check(player.rate == 1, "Power recovery")
            @MainActor func libraryMenu() -> NSMenu {
                app.menuNeedsUpdate(menu)
                return menu.item(withTitle: "Backgrounds")!.submenu!
            }
            let choices = libraryMenu()
            check(choices.items.prefix(2).map(\.title) == Background.bundled.map { $0.info.name } &&
                  choices.items.prefix(2).allSatisfy { $0.image != nil } &&
                  choices.items.first?.state == .on, "Bundled library thumbnails and initial selection")
            for index in [1, 0] {
                if index == 0 { app.toggle() }
                libraryMenu().performActionForItem(at: index)
                try await Task.sleep(for: .seconds(1))
                let expected = Background.bundled[index]
                check(app.current?.id == expected.id && libraryMenu().items[index].state == .on &&
                      player.rate == (index == 0 ? 0 : 1) &&
                      engine.desktops.values.allSatisfy { $0.video.isReadyForDisplay } &&
                      !accent.windows.isEmpty && accent.windows.values.allSatisfy {
                          descendants($0.contentView!.layer!).contains { $0.name == "art." + expected.info.art.rawValue }
                      }, "Switch wallpaper and bar to " + expected.info.name + " preserving pause state")
            }
            app.toggle()
            try await app.importBackground(Background.bundled[1].url, art: .rain)
            let plain = app.current!
            defer { if plain.imported { try? FileManager.default.removeItem(at: plain.url.deletingLastPathComponent()) } }
            let package = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".violettheme")
            defer { try? FileManager.default.removeItem(at: package) }
            _ = try await Movie.write(Background.bundled[0].url, info: ThemeInfo(name: "Test Silk", art: .silk), to: package)
            app.application(NSApp, open: [package])
            try await Task.sleep(for: .seconds(2))
            let imported = app.current!
            defer { if imported.imported { try? FileManager.default.removeItem(at: imported.url.deletingLastPathComponent()) } }
            let saved = UserDefaults.standard.string(forKey: "backgroundID")
            let catalog = Movie.catalog()
            check(catalog.contains { $0.id == plain.id && $0.info.art == .rain } &&
                  catalog.contains { $0.id == saved && $0.info.art == .silk && $0.imported } &&
                  imported.id == saved && player.rate == 1, "Package import retains plain video and remembers selection")
            do {
                try await app.importBackground(package.appendingPathComponent("preview.jpg"), art: .snow)
                check(false, "Reject invalid media")
            } catch {
                check(app.current?.id == saved && Movie.catalog().count == catalog.count, "Failed import preserves library and selection")
            }
            app.applyOverlay(night, to: imported)
            try await app.removeImport(imported)
            check(!FileManager.default.fileExists(atPath: imported.url.path) &&
                  FileManager.default.fileExists(atPath: package.path) &&
                  OverlaySettings.read(for: imported.id, original: imported.info) == OverlaySettings(imported.info),
                  "Removing import clears its override and preserves source package")
            try await Task.sleep(for: .seconds(1))
            check(player.rate == 1 && app.current?.id == "ember-coast" &&
                  engine.desktops.values.allSatisfy { $0.video.isReadyForDisplay }, "Restore original background")
            app.applyOverlay(forest, to: mist)
            try await validateGroups(app, rainID: plain.id, check: check)
            app.applyOverlay(night, to: coast)
            UserDefaults.standard.synchronize()
        } catch {
            print(error)
            failures += 1
        }
        print("Failures:", failures)
        engine.stop()
        exit(failures == 0 ? 0 : 1)
    }
}

@MainActor
private func validateGroups(_ app: App, rainID: String, check: (Bool, String) -> Void) async throws {
    let engine = app.playback
    let menu = app.status.menu!
    func submenu(_ name: String) -> NSMenu {
        app.menuNeedsUpdate(menu)
        return menu.item(withTitle: name)!.submenu!
    }
    func until(_ seconds: Double, _ condition: () -> Bool) async throws -> Bool {
        let limit = CACurrentMediaTime() + seconds
        while CACurrentMediaTime() < limit {
            if condition() { return true }
            try await Task.sleep(for: .milliseconds(20))
        }
        return condition()
    }
    func checkMenu(_ summary: String, grouped: Bool) {
        app.menuNeedsUpdate(menu)
        let header = menu.items.first?.view as? PlaybackHeader
        check(header?.accessibilityLabel() == summary &&
              menu.item(withTitle: "Groups")?.state == (grouped ? .on : .off) &&
              menu.item(withTitle: "Backgrounds")?.state == (grouped ? .off : .on) &&
              (menu.item(withTitle: "Stop Group")?.isEnabled == true) == grouped,
              "Menu shows " + summary)
    }
    checkMenu("Single Background · Playing, Ember Coast", grouped: false)
    let ids = Set(app.backgrounds.map(\.id))
    let single = AnimationGroup(name: "Solo", entries: [.init(backgroundID: "ember-coast", seconds: 1)])
    let group = AnimationGroup(name: "Rotation", entries: [
        .init(backgroundID: "ember-coast", seconds: 1),
        .init(backgroundID: "jade-mist", seconds: 2),
        .init(backgroundID: rainID, seconds: 1)
    ])
    let first = engine.player
    app.saveGroup(single, play: true)
    app.saveGroup(group, play: false)
    try await Task.sleep(for: .milliseconds(1200))
    checkMenu("Group · Playing, Solo, 1 of 1 · Ember Coast", grouped: true)
    let groups = submenu("Groups")
    check(groups.item(withTitle: "New Group…")?.isEnabled == true &&
          groups.item(withTitle: single.name)?.state == .on && engine.player === first &&
          engine.desktops.values.allSatisfy { $0.incoming == nil }, "One-item group loops in place")
    app.toggle()
    groups.performActionForItem(at: groups.indexOfItem(withTitle: group.name))
    try await Task.sleep(for: .milliseconds(1200))
    checkMenu("Group · Paused, Rotation, 1 of 3 · Ember Coast", grouped: true)
    check(app.library.active == group && app.library.index == 0 && first.rate == 0 &&
          engine.desktops.values.allSatisfy { $0.incoming == nil }, "Paused group holds the first duration")
    app.toggle()
    let start = CACurrentMediaTime()
    let begun = try await until(4) {
        engine.desktops.values.allSatisfy { ($0.incoming?.presentation()?.opacity ?? 0) > 0.12 }
    }
    check(begun && CACurrentMediaTime() - start >= 1 && engine.desktops.values.allSatisfy {
        $0.video.isReadyForDisplay && $0.video.opacity == 1 && $0.incoming?.isReadyForDisplay == true &&
        $0.incoming?.player?.rate == 1 && $0.incoming?.player?.isMuted == true
    }, "Ready, moving layers on each screen after first duration")
    if begun && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
        app.toggle()
        try await Task.sleep(for: .milliseconds(100))
        let held = engine.desktops.values.first?.incoming?.presentation()?.opacity ?? -1
        try await Task.sleep(for: .milliseconds(500))
        check(engine.accent.windows.values.allSatisfy {
            guard let opacity = $0.contentView?.layer?.presentation()?.opacity else { return false }
            return abs(opacity + held - 1) < 0.04
        }, "Outgoing bar fades in sync with the incoming video")
        check(held > 0 && held < 1 && engine.desktops.values.allSatisfy {
            $0.incoming?.player?.rate == 0 && $0.video.player?.rate == 0 &&
            abs(($0.incoming?.presentation()?.opacity ?? -1) - held) < 0.03
        }, "Manual pause freezes both players and blend opacity")
        engine.conditions.locked = true
        app.toggle()
        engine.syncScreens()
        check(engine.accent.windows.isEmpty && engine.player.rate == 0, "Locked mid-blend hides art and holds playback")
        engine.conditions.locked = false
    }
    var samples = 0
    var smooth = true
    var previous: Float = 0
    let advanced = try await until(4) {
        if let desktop = engine.desktops.values.first, let opacity = desktop.incoming?.presentation()?.opacity {
            if opacity + 0.02 < previous || !desktop.video.isReadyForDisplay { smooth = false }
            previous = opacity
            samples += 1
        }
        return app.library.index == 1
    }
    print("Blend samples", samples, "last opacity", previous)
    check(advanced && samples > 1 && smooth && previous > 0.90 && engine.player !== first && first.rate == 0 &&
          first.items().isEmpty && engine.accent.art == .canopy && engine.accent.settings.speed == 1.5 &&
          engine.accent.settings.opacity == 0.6 && engine.desktops.values.allSatisfy {
            $0.incoming == nil && $0.video.player === engine.player && $0.video.isReadyForDisplay
        }, "Smooth blend promotes the ready layer, switches bar and releases old queue")
    check((menu.items.first?.view as? PlaybackHeader)?.accessibilityLabel() ==
          "Group · Playing, Rotation, 2 of 3 · Jade Mist", "Menu header updates when group advances")
    let restored = GroupLibrary.read(from: .standard, available: ids)
    check(restored == app.library && restored.index == 1 && restored.active == group, "Group order, durations and position persist")
    try await Task.sleep(for: .milliseconds(1500))
    check(app.library.index == 1 && engine.desktops.values.allSatisfy { $0.incoming == nil }, "Second entry holds its longer duration")
    check(try await until(5) { app.library.index == 2 && engine.accent.art == .rain }, "Group advances in order")
    check(try await until(6) { app.library.index == 0 && engine.accent.art == .tides &&
        engine.accent.palette != nil }, "Last entry blends back to first with bundled colors")
    check(try await until(3) { engine.desktops.values.first?.incoming != nil }, "Another cycle starts")
    submenu("Backgrounds").performActionForItem(at: 0)
    try await Task.sleep(for: .milliseconds(2300))
    check(app.library.active == nil && app.current?.id == "ember-coast" &&
          engine.desktops.values.allSatisfy { $0.incoming == nil && $0.video.isReadyForDisplay },
          "Selecting current wallpaper cancels rotation and pending blend")
    let repeated = AnimationGroup(name: "Repeated", entries: [
        .init(backgroundID: "ember-coast", seconds: 1), .init(backgroundID: "ember-coast", seconds: 2)
    ])
    let retained = engine.player
    app.saveGroup(repeated, play: true)
    check(try await until(2) { app.library.index == 1 } && retained === engine.player,
          "Repeated entries have independent durations without restarting the movie")
    var reordered = repeated
    reordered.entries.reverse()
    app.saveGroup(reordered, play: false)
    check(app.library.index == 0 && app.library.entryID == repeated.entries[1].id,
          "Editing the active group preserves the current entry through reorder")
    app.menuNeedsUpdate(menu)
    menu.performActionForItem(at: menu.indexOfItem(withTitle: "Stop Group"))
    checkMenu("Single Background · Playing, Ember Coast", grouped: false)
    check(app.library.active == nil && engine.player === retained && retained.rate == 1,
          "Stop Group leaves the current video playing")
    var copy = restored
    copy.reconcile(available: ["jade-mist"])
    check(copy.groups.count == 1 && copy.active?.entries.count == 1 && copy.index == 0,
          "Missing movies are pruned without leaving empty groups")
    copy.remove(group.id)
    check(copy.groups.isEmpty && copy.active == nil, "Deleting the active group clears saved selection")
}
