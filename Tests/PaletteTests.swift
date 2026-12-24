import AVFoundation
import CoreGraphics

@main
struct PaletteTests {
    static func synthetic(_ colors: [CGColor]) -> BarPalette {
        let context = CGContext(data: nil, width: 96, height: 54, bitsPerComponent: 8,
                                bytesPerRow: 96 * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        for (index, color) in colors.enumerated() {
            context.setFillColor(color)
            context.fill(CGRect(x: index * 32, y: 0, width: 32, height: 54))
        }
        return BarPalette.accents(in: context.makeImage()!)
    }

    static func rgb(_ color: CGColor) -> [Int] {
        let components = color.components!
        precondition(color.colorSpace?.name == CGColorSpace.sRGB && components.count == 4)
        precondition(components[3] == 1 && components.allSatisfy { (0...1).contains($0) })
        return components.prefix(3).map { Int(($0 * 255).rounded()) }
    }

    static func main() async {
        let warm = CGColor(srgbRed: 0.90, green: 0.30, blue: 0.12, alpha: 1)
        let cold = CGColor(srgbRed: 0.10, green: 0.60, blue: 0.95, alpha: 1)
        let gray = CGColor(srgbRed: 0.30, green: 0.30, blue: 0.30, alpha: 1)
        let bars = synthetic([warm, gray, cold])
        let a = rgb(bars.left), b = rgb(bars.center), c = rgb(bars.right)
        precondition(a[0] > a[1] && a[1] > a[2])
        precondition(c[2] > c[1] && c[1] > c[0])
        precondition(b.max()! - b.min()! < 20)
        print("Warm, neutral and cool regions", a, b, c)

        for neutral in [CGColor.black, CGColor.white] {
            let result = synthetic([neutral, neutral, neutral])
            precondition([result.left, result.center, result.right].map(rgb).allSatisfy { $0 == b })
        }
        let missing = AVURLAsset(url: URL(fileURLWithPath: "/dev/null"))
        let fallback = await BarPalette.sample(missing)
        precondition(fallback.center == BarPalette.fallback.center)
        print("Black, white and unreadable frame handling passed")

        let path = CommandLine.arguments.dropFirst().first ?? "Resources/Themes/ember-coast.mp4"
        let asset = AVURLAsset(url: URL(fileURLWithPath: path))
        let palette = await BarPalette.sample(asset)
        let colors = [palette.left, palette.center, palette.right].map(rgb)
        precondition(colors != [BarPalette.fallback.left, BarPalette.fallback.center, BarPalette.fallback.right].map(rgb))
        print("Sampled movie", colors)
    }
}
