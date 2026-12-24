import AVFoundation
import Foundation
import ImageIO
import UniformTypeIdentifiers

struct Background: Sendable {
    let id: String
    let info: ThemeInfo
    let url: URL
    let preview: URL?
    var imported: Bool { UUID(uuidString: id) != nil }

    static var bundled: [Background] {
        guard let base = Bundle.main.resourceURL else { return [] }
        let themes = base.appendingPathComponent("Themes")
        return [
            Background(id: "ember-coast", info: ThemeInfo(name: "Ember Coast", art: .tides,
                       colors: ["D76158", "FFA849", "F25E78"]),
                       url: themes.appendingPathComponent("ember-coast.mp4"),
                       preview: themes.appendingPathComponent("ember-coast.jpg")),
            Background(id: "jade-mist", info: ThemeInfo(name: "Jade Mist", art: .canopy,
                       colors: ["239D87", "91DEAD", "289CA6"]),
                       url: themes.appendingPathComponent("jade-mist.mp4"),
                       preview: themes.appendingPathComponent("jade-mist.jpg"))
        ]
    }

    static func read(_ folder: URL) throws -> Background {
        let manifest = folder.appendingPathComponent("theme.json")
        guard Movie.regular(manifest), (try manifest.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0) < 16384,
              let movie = Movie.extensions.map({ folder.appendingPathComponent("video." + $0) }).first(where: Movie.regular)
        else { throw CocoaError(.fileReadCorruptFile) }
        let info = try JSONDecoder().decode(ThemeInfo.self, from: Data(contentsOf: manifest))
        try info.validate()
        return Background(id: folder.lastPathComponent, info: info, url: movie,
                          preview: folder.appendingPathComponent("preview.jpg"))
    }
}

enum Movie {
    static let extensions = ["mp4", "mov", "m4v"]
    static func regular(_ url: URL) -> Bool {
        guard url.isFileURL else { return false }
        return (try? url.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey]))
            .map { $0.isRegularFile == true && $0.isSymbolicLink != true } ?? false
    }

    static var library: URL {
        URL.applicationSupportDirectory.appending(path: "Violet", directoryHint: .isDirectory)
    }

    static func catalog(in root: URL = library) -> [Background] {
        let result = Background.bundled
        let folders = (try? FileManager.default.contentsOfDirectory(at: root, includingPropertiesForKeys: nil,
                                                                     options: [.skipsHiddenFiles])) ?? []
        let imports = folders.filter { UUID(uuidString: $0.lastPathComponent) != nil }
            .compactMap { try? Background.read($0) }
            .sorted { $0.info.name.localizedStandardCompare($1.info.name) == .orderedAscending }
        return result + imports
    }

    static func validate(_ url: URL) async throws -> AVURLAsset {
        guard url.isFileURL else { throw CocoaError(.fileReadUnsupportedScheme) }
        let asset = AVURLAsset(url: url, options: [
            AVURLAssetReferenceRestrictionsKey: AVAssetReferenceRestrictions.forbidAll.rawValue
        ])
        let (playable, duration) = try await asset.load(.isPlayable, .duration)
        guard playable, duration.seconds.isFinite, duration.seconds > 0,
              let track = try await asset.loadTracks(withMediaType: .video).first,
              try await track.load(.isDecodable) else { throw CocoaError(.fileReadCorruptFile) }
        return asset
    }

    static func poster(_ asset: AVURLAsset, to url: URL, size: CGFloat = 240) async throws {
        let generator = AVAssetImageGenerator(asset: asset)
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(width: size, height: size)
        let time = try await asset.load(.duration)
        let image = try await generator.image(at: CMTimeMultiplyByFloat64(time, multiplier: 0.17)).image
        guard let out = CGImageDestinationCreateWithURL(url as CFURL, UTType.jpeg.identifier as CFString, 1, nil)
        else { throw CocoaError(.fileWriteUnknown) }
        CGImageDestinationAddImage(out, image, [kCGImageDestinationLossyCompressionQuality: 0.93] as CFDictionary)
        guard CGImageDestinationFinalize(out) else { throw CocoaError(.fileWriteUnknown) }
    }

    // Build in a sibling staging directory. The library only sees complete themes.
    static func write(_ source: URL, info: ThemeInfo, to folder: URL) async throws -> Background {
        try info.validate()
        let ext = source.pathExtension.lowercased()
        guard extensions.contains(ext), regular(source) else { throw CocoaError(.fileReadUnsupportedScheme) }
        let fm = FileManager.default
        let stage = folder.deletingLastPathComponent().appendingPathComponent("." + UUID().uuidString)
        try fm.createDirectory(at: stage, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: stage) }
        let video = stage.appendingPathComponent("video." + ext)
        try fm.copyItem(at: source, to: video)
        let asset = try await validate(video)
        try await poster(asset, to: stage.appendingPathComponent("preview.jpg"))
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try encoder.encode(info).write(to: stage.appendingPathComponent("theme.json"))
        try fm.moveItem(at: stage, to: folder)
        return try Background.read(folder)
    }

    static func imported(_ source: URL, art: BarArt, existing: [Background], in root: URL = library) async throws -> Background {
        let scope = source.startAccessingSecurityScopedResource()
        defer { if scope { source.stopAccessingSecurityScopedResource() } }
        let package = source.pathExtension.lowercased() == "violettheme" ? try Background.read(source) : nil
        var info = package?.info ?? ThemeInfo(name: String(source.deletingPathExtension().lastPathComponent.prefix(74)), art: art)
        let base = info.name
        var serial = 2
        while existing.contains(where: { $0.info.name.localizedCaseInsensitiveCompare(info.name) == .orderedSame }) {
            info.name = String(base.prefix(72)) + " (\(serial))"
            serial += 1
        }
        return try await write(package?.url ?? source, info: info, to: root.appendingPathComponent(UUID().uuidString))
    }
}
