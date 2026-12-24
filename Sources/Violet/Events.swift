import AppKit
import IOKit.ps

@MainActor
final class Events: NSObject {
    private let playback: Playback
    private var powerSource: CFRunLoopSource?
    private let workspace = NSWorkspace.shared.notificationCenter
    private let distributed = DistributedNotificationCenter.default()

    init(_ playback: Playback) {
        self.playback = playback
        super.init()
        let center = NotificationCenter.default
        center.addObserver(self, selector: #selector(occlusion), name: NSWindow.didChangeOcclusionStateNotification, object: nil)
        center.addObserver(self, selector: #selector(displays), name: NSApplication.didChangeScreenParametersNotification, object: nil)
        center.addObserver(self, selector: #selector(power), name: .NSProcessInfoPowerStateDidChange, object: nil)
        for name in [NSWorkspace.willSleepNotification, NSWorkspace.didWakeNotification,
                     NSWorkspace.screensDidSleepNotification, NSWorkspace.screensDidWakeNotification,
                     NSWorkspace.sessionDidResignActiveNotification, NSWorkspace.sessionDidBecomeActiveNotification,
                     NSWorkspace.accessibilityDisplayOptionsDidChangeNotification,
                     NSWorkspace.activeSpaceDidChangeNotification] {
            workspace.addObserver(self, selector: #selector(change), name: name, object: nil)
        }
        for name in [Self.lock, Self.unlock] {
            distributed.addObserver(self, selector: #selector(change), name: name,
                                    object: nil, suspensionBehavior: .deliverImmediately)
        }
        powerSource = IOPSNotificationCreateRunLoopSource({ pointer in
            guard let pointer else { return }
            MainActor.assumeIsolated {
                Unmanaged<Events>.fromOpaque(pointer).takeUnretainedValue().power()
            }
        }, Unmanaged.passUnretained(self).toOpaque())?.takeRetainedValue()
        if let powerSource { CFRunLoopAddSource(CFRunLoopGetMain(), powerSource, .commonModes) }
        // Best-effort initial state when started inside an already locked session.
        let session = CGSessionCopyCurrentDictionary() as? [String: Any]
        playback.conditions.locked = session?["CGSSessionScreenIsLocked"] as? Bool ?? false
        power()
    }

    static let lock = Notification.Name("com.apple.screenIsLocked")
    static let unlock = Notification.Name("com.apple.screenIsUnlocked")

    @objc func change(_ note: Notification) {
        switch note.name {
        case NSWorkspace.willSleepNotification: playback.conditions.sleeping = true
        case NSWorkspace.didWakeNotification:
            playback.conditions.sleeping = false
            power()
            displays()
        case NSWorkspace.screensDidSleepNotification: playback.conditions.displaysAsleep = true
        case NSWorkspace.screensDidWakeNotification: playback.conditions.displaysAsleep = false
        case NSWorkspace.sessionDidResignActiveNotification: playback.conditions.inactive = true
        case NSWorkspace.sessionDidBecomeActiveNotification: playback.conditions.inactive = false
        case Self.lock: playback.conditions.locked = true
        case Self.unlock: playback.conditions.locked = false
        default:
            playback.refreshAccents()
            playback.update()
        }
    }

    @objc private func displays() { playback.syncScreens() }

    @objc private func occlusion(_ note: Notification) {
        if note.object is Desktop { playback.update() }
    }

    @objc func power() {
        var state = playback.conditions
        if let snapshot = IOPSCopyPowerSourcesInfo()?.takeRetainedValue() {
            state.onBattery = IOPSGetProvidingPowerSourceType(snapshot)?.takeUnretainedValue() as String? == kIOPSBatteryPowerValue
        }
        state.lowPower = ProcessInfo.processInfo.isLowPowerModeEnabled
        playback.conditions = state
    }

    func stop() {
        if let powerSource { CFRunLoopSourceInvalidate(powerSource) }
        workspace.removeObserver(self)
        distributed.removeObserver(self)
        NotificationCenter.default.removeObserver(self)
    }
}
