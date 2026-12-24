import AppKit

// Emulate opaque coverage without taking focus or covering any user windows.
let app = NSApplication.shared
app.setActivationPolicy(.accessory)
let covers = NSScreen.screens.map { screen in
    let window = NSWindow(contentRect: screen.frame, styleMask: .borderless,
                          backing: .buffered, defer: false)
    window.level = .init(rawValue: Int(CGWindowLevelForKey(.desktopIconWindow)) - 1)
    window.ignoresMouseEvents = true
    window.hasShadow = false
    window.isOpaque = true
    window.backgroundColor = NSColor(srgbRed: 0.14, green: 0.1, blue: 0.21, alpha: 1)
    window.setFrame(screen.frame, display: true)
    window.orderFrontRegardless()
    return window
}
DispatchQueue.main.asyncAfter(deadline: .now() + 14) { NSApp.terminate(nil) }
app.run()
