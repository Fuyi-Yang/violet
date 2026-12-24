import Foundation
import CoreGraphics

enum BarArt: String, Codable, CaseIterable, Sendable {
    case starlight, tides, canopy, silk, petals, rain, snow, embers, lotus

    var title: String {
        switch self {
        case .starlight: "Starlight"
        case .tides: "Tides"
        case .canopy: "Canopy"
        case .silk: "Silk Gradient"
        case .petals: "Petals"
        case .rain: "Rain"
        case .snow: "Snowfall"
        case .embers: "Embers"
        case .lotus: "Moonlit Lotus"
        }
    }

    var drop: CGFloat {
        switch self {
        case .silk: 0
        case .lotus: 26 // room for the spring travel below the seam
        default: 16
        }
    }
}

/// A portable theme contains data only. A manifest never supplies a file path.
struct ThemeInfo: Codable, Equatable, Sendable {
    var name: String
    let art: BarArt
    var colors: [String] = []

    var palette: BarPalette? {
        guard colors.count == 3 else { return nil }
        let rgb = colors.compactMap { code -> CGColor? in
            guard code.count == 6, code.allSatisfy(\.isHexDigit), let n = UInt32(code, radix: 16) else { return nil }
            return CGColor(srgbRed: CGFloat(n >> 16) / 255, green: CGFloat((n >> 8) & 255) / 255,
                           blue: CGFloat(n & 255) / 255, alpha: 1)
        }
        guard rgb.count == 3 else { return nil }
        return BarPalette(left: rgb[0], center: rgb[1], right: rgb[2])
    }

    func validate() throws {
        guard !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              name.count <= 80, name.rangeOfCharacter(from: .controlCharacters) == nil,
              colors.isEmpty || palette != nil else { throw CocoaError(.fileReadCorruptFile) }
    }
}

/// Local overrides belong to the library entry, never to the source theme or video.
struct OverlaySettings: Codable, Equatable {
    var art: BarArt
    var colors: [String]
    var opacity = 1.0
    var speed = 1.0

    init(_ theme: ThemeInfo) {
        art = theme.art
        colors = theme.colors
    }

    var palette: BarPalette? { ThemeInfo(name: "Overlay", art: art, colors: colors).palette }
    private var valid: Bool {
        (0...1).contains(opacity) && (0.25...2).contains(speed) && (colors.isEmpty || palette != nil)
    }

    static func read(for id: String, original: ThemeInfo, in prefs: UserDefaults = .standard) -> Self {
        guard let data = prefs.data(forKey: "overlay." + id),
              let value = try? JSONDecoder().decode(Self.self, from: data), value.valid
        else { return Self(original) }
        return value
    }

    func save(for id: String, original: ThemeInfo, in prefs: UserDefaults = .standard) {
        if self == Self(original) {
            Self.remove(for: id, in: prefs)
        } else if valid, let data = try? JSONEncoder().encode(self) {
            prefs.set(data, forKey: "overlay." + id)
        }
    }

    static func remove(for id: String, in prefs: UserDefaults = .standard) {
        prefs.removeObject(forKey: "overlay." + id)
    }
}
