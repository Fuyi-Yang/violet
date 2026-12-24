import AVFoundation
import CoreGraphics

/// One set of accents per movie, shared by every display.
struct BarPalette: Sendable {
    let left: CGColor
    let center: CGColor
    let right: CGColor

    // The tint stays in screen coordinates so water below the bar can
    // continue the very same color at each point along the separator.
    static let tintLocations: [NSNumber] = [0, 0.125, 0.21, 0.315, 0.49, 0.62, 0.72, 0.88, 1]
    var tintColors: [CGColor] {
        func ink(_ source: CGColor, _ opacity: CGFloat, _ brightness: CGFloat) -> CGColor {
            let c = source.components!
            return CGColor(srgbRed: c[0] * brightness, green: c[1] * brightness,
                           blue: c[2] * brightness, alpha: opacity)
        }
        return [
            ink(left, 0.33, 0.98), ink(center, 0.26, 0.88),
            ink(right, 0.34, 0.85), ink(left, 0.31, 0.98),
            ink(center, 0.33, 0.94), ink(right, 0.31, 0.91),
            ink(left, 0.34, 0.95), ink(center, 0.27, 0.86),
            ink(left, 0.34, 0.96)
        ]
    }

    static let fallback = BarPalette(
        left: CGColor(srgbRed: 0.47, green: 0.31, blue: 1, alpha: 1),
        center: CGColor(srgbRed: 1, green: 0.36, blue: 0.79, alpha: 1),
        right: CGColor(srgbRed: 0.63, green: 0.29, blue: 1, alpha: 1)
    )

    static func sample(_ asset: AVURLAsset) async -> BarPalette {
        guard let duration = try? await asset.load(.duration),
              duration.seconds.isFinite, !Task.isCancelled else { return fallback }
        let generator = AVAssetImageGenerator(asset: asset)
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(width: 144, height: 96)
        // Skip black opening frames. Allow a nearby keyframe to minimize seek work.
        let time = CMTimeMultiplyByFloat64(duration, multiplier: 0.17)
        guard let frame = try? await generator.image(at: time).image,
              !Task.isCancelled else { return fallback }
        return accents(in: frame)
    }

    static func accents(in frame: CGImage) -> BarPalette {
        let width = 96, height = 54
        let rgba = CGBitmapInfo.byteOrder32Big.rawValue | CGImageAlphaInfo.premultipliedLast.rawValue
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8,
                                      bytesPerRow: width * 4, space: space, bitmapInfo: rgba),
              let data = context.data else { return fallback }
        context.draw(frame, in: CGRect(x: 0, y: 0, width: width, height: height))
        let pixels = data.assumingMemoryBound(to: UInt8.self)

        func accent(_ third: Int) -> CGColor {
            var sum = SIMD3<Double>.zero
            var weight = 0.0
            for y in 0..<height {
                // Anchor the center to the sky/top edge. Gather the flanking
                // accents from the full height to retain contrasting streaks.
                let proximity = Double(height - y) / Double(height)
                let coverage = third == 1 ? pow(proximity, 4) : 1.0
                for x in (third * width / 3)..<((third + 1) * width / 3) {
                    let i = 4 * (y * width + x)
                    let rgb = SIMD3<Double>(Double(pixels[i]), Double(pixels[i + 1]), Double(pixels[i + 2])) / 255
                    let chroma = rgb.max() - rgb.min()
                    // Favor colored light over black bars, white text and gray shadows.
                    let score = chroma * chroma * rgb.max() * coverage
                    sum += rgb * score
                    weight += score
                }
            }
            guard weight > 0.5 else {
                return CGColor(srgbRed: 0.80, green: 0.82, blue: 0.86, alpha: 1)
            }
            let average = sum / weight
            // Normalize peak intensity, limiting gain on dim, low-chroma footage.
            let rgb = average * min(2.5, 1 / average.max())
            return CGColor(srgbRed: rgb.x, green: rgb.y, blue: rgb.z, alpha: 1)
        }

        return withExtendedLifetime(context) {
            BarPalette(left: accent(0), center: accent(1), right: accent(2))
        }
    }
}
