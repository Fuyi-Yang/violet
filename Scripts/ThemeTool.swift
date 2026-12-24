import AVFoundation
import Foundation

@main
struct ThemeTool {
    static func main() async {
        do {
            let args = Array(CommandLine.arguments.dropFirst())
            guard args.count >= 2 else { throw Usage() }
            let source = URL(fileURLWithPath: args[1])
            switch args[0] {
            case "pack" where args.count == 5 || args.count == 8:
                let output = URL(fileURLWithPath: args[2], isDirectory: true)
                guard let art = BarArt(rawValue: args[4]), output.pathExtension == "violettheme" else { throw Usage() }
                let info = ThemeInfo(name: args[3], art: art, colors: Array(args.dropFirst(5)))
                let result = try await Movie.write(source, info: info, to: output)
                print("Created", result.info.name, "at", output.path)
            case "poster" where args.count == 3:
                let output = URL(fileURLWithPath: args[2])
                guard !FileManager.default.fileExists(atPath: output.path) else { throw CocoaError(.fileWriteFileExists) }
                try await Movie.poster(Movie.validate(source), to: output)
            case "check" where args.count == 2:
                let package = source.pathExtension == "violettheme" ? try Background.read(source) : nil
                if let package { print(package.info.name, package.info.art.rawValue, package.info.colors) }
                let asset = try await Movie.validate(package?.url ?? source)
                guard let track = try await asset.loadTracks(withMediaType: .video).first else {
                    throw CocoaError(.fileReadCorruptFile)
                }
                let (size, fps) = try await track.load(.naturalSize, .nominalFrameRate)
                let duration = try await asset.load(.duration)
                let audio = try await asset.loadTracks(withMediaType: .audio).count
                print(Int(size.width), "×", Int(size.height), fps, "fps", duration.seconds, "seconds", audio, "audio tracks")
                let gen = AVAssetImageGenerator(asset: asset)
                gen.appliesPreferredTrackTransform = true
                gen.maximumSize = CGSize(width: 192, height: 192)
                gen.requestedTimeToleranceBefore = .zero
                gen.requestedTimeToleranceAfter = .zero
                let step = 1 / max(1, Double(fps))
                func sample(_ seconds: Double) async throws -> [UInt8] {
                    let image = try await gen.image(at: CMTime(seconds: seconds, preferredTimescale: 60000)).image
                    let ctx = CGContext(data: nil, width: 128, height: 72, bitsPerComponent: 8, bytesPerRow: 512,
                                        space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
                    ctx.draw(image, in: CGRect(x: 0, y: 0, width: 128, height: 72))
                    return withExtendedLifetime(ctx) {
                        Array(UnsafeBufferPointer(start: ctx.data!.assumingMemoryBound(to: UInt8.self), count: 512 * 72))
                    }
                }
                func difference(_ a: [UInt8], _ b: [UInt8]) -> Double {
                    Double(zip(a,b).reduce(0) { $0 + abs(Int($1.0) - Int($1.1)) }) / Double(a.count / 4 * 3)
                }
                let a = try await sample(0)
                // Sample near the center of each frame to avoid rounding back across a boundary.
                let b = try await sample(min(step * 1.5, duration.seconds * 0.75))
                let middle = try await sample(duration.seconds / 2)
                let y = try await sample(max(0, duration.seconds - step * 1.5))
                let z = try await sample(max(0, duration.seconds - step / 2))
                print(String(format: "Mean absolute RGB difference (0–255)  first step %.3f  half loop %.3f  last step %.3f  seam %.3f",
                             difference(a,b), difference(a,middle), difference(y,z), difference(z,a)))
            default: throw Usage()
            }
        } catch {
            if error is Usage {
                print("theme-tool pack VIDEO OUTPUT.violettheme NAME ART [RRGGBB RRGGBB RRGGBB]")
                print("theme-tool check VIDEO_OR_PACKAGE   |   theme-tool poster VIDEO OUTPUT.jpg")
                print("Bar artwork", BarArt.allCases.map(\.rawValue).joined(separator: ", "))
            } else { print("Cannot process theme.", error.localizedDescription) }
            exit(1)
        }
    }
    struct Usage: Error {}
}
