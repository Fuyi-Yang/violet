import Foundation

@main
struct OverlayTests {
    static func main() throws {
        let suite = "OverlayTests." + UUID().uuidString
        let prefs = UserDefaults(suiteName: suite)!
        defer { prefs.removePersistentDomain(forName: suite) }
        let first = ThemeInfo(name: "Coast", art: .tides, colors: ["D76158","FFA849","F25E78"])
        let second = ThemeInfo(name: "Local video", art: .rain)
        let original = OverlaySettings(first)
        var a = original
        a.art = .starlight
        a.colors = ["112233","456789","00FF00"]
        a.opacity = 0.45
        a.speed = 0.75
        a.save(for: "a", original: first, in: prefs)
        var b = OverlaySettings(second)
        b.opacity = 0
        b.speed = 2
        b.save(for: "b", original: second, in: prefs)
        let reloaded = UserDefaults(suiteName: suite)!
        func readA() -> OverlaySettings { .read(for: "a", original: first, in: reloaded) }
        func readB() -> OverlaySettings { .read(for: "b", original: second, in: reloaded) }
        precondition(readA() == a && readA().palette != nil && readB() == b && readB().palette == nil)
        original.save(for: "a", original: first, in: prefs)
        precondition(readA() == original && readB() == b)
        for invalid in [-1.0, 0, 2.1] {
            a.speed = invalid
            prefs.set(try JSONEncoder().encode(a), forKey: "overlay.a")
            precondition(readA() == original)
        }
        a.speed = 1
        a.colors = ["BAD"]
        prefs.set(try JSONEncoder().encode(a), forKey: "overlay.a")
        precondition(readA() == original)
        prefs.set(Data([0]), forKey: "overlay.a")
        precondition(readA() == original)
        OverlaySettings.remove(for: "b", in: prefs)
        precondition(readB() == OverlaySettings(second))
        print("PASS independent settings, restoration, reset, corrupt data, removal")
    }
}
