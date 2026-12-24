// Offline compiler for still-image themes. The installed app only plays the resulting movie.
// swiftc -O -parse-as-library Scripts/AnimateStill.swift -o .build/animate-still
import AVFoundation
import CoreGraphics
import ImageIO
import Metal
import VideoToolbox

private let usage = """
Usage: animate-still INPUT_IMAGE OUTPUT.mp4 [options]
  --effect motes|petals|rain|embers|snow|water  (default motes)
  --color RRGGBB            Accent, optionally prefixed with #
  --region x,y,w,h          Draw only in this rectangle (default full frame)
  --protect x,y,w,h         Leave this rectangle free of effects, e.g. a face
  --intensity 0.1...2       Density and light, default 1
  --seconds 2...60          Whole seconds, default 12
  --fps 24...60             Integer frame rate, default 60
Coordinates are fractions of the image measured from its upper left. The movie is
silent H.264 and fits the original aspect within 2560x1440 without upscaling.
Use a new output filename. Existing files will not be overwritten.
"""

private struct Failure: LocalizedError {
    let errorDescription: String?
    init(_ message: String) { errorDescription = message }
}

private enum Effect: Int, CaseIterable {
    case motes, petals, rain, embers, snow, water
    var accent: UInt32 { [0xffdf9a, 0xffb0c4, 0xbbe0ff, 0xff8835, 0xe2f4ff, 0xbeedff][rawValue] }
    var count: Int { [112, 56, 550, 134, 202, 210][rawValue] }
}

private struct Options {
    let source: URL
    let target: URL
    var effect = Effect.motes
    var color: UInt32?
    var region = SIMD4<Float>(0, 0, 1, 1)
    var protect = SIMD4<Float>.zero
    var intensity: Float = 1
    var seconds = 12
    var fps = 60

    init(_ args: [String]) throws {
        guard args.count >= 2, args.count.isMultiple(of: 2) else { throw Failure(usage) }
        source = URL(fileURLWithPath: args[0])
        target = URL(fileURLWithPath: args[1])
        guard target.pathExtension.lowercased() == "mp4" else { throw Failure("Output must end in .mp4") }
        guard !FileManager.default.fileExists(atPath: target.path) else {
            throw Failure("Choose a new output path. Already exists: \(target.path)")
        }
        for i in stride(from: 2, to: args.count, by: 2) {
            let flag = args[i], value = args[i + 1]
            let invalid = Failure("Invalid \(flag) \(value)\n\(usage)")
            switch flag {
            case "--effect":
                guard let selected = Effect.allCases.first(where: { String(describing: $0) == value }) else { throw invalid }
                effect = selected
            case "--color":
                let hex = value.hasPrefix("#") ? String(value.dropFirst()) : value
                guard hex.count == 6, hex.allSatisfy(\.isHexDigit), let rgb = UInt32(hex, radix: 16) else { throw invalid }
                color = rgb
            case "--region", "--protect":
                let parts = value.components(separatedBy: ",")
                let r = parts.compactMap { Float($0) }
                guard parts.count == 4, r.count == 4, r.allSatisfy({ (0...1).contains($0) }),
                      r[2] > 0, r[3] > 0, r[0]+r[2] <= 1, r[1]+r[3] <= 1 else { throw invalid }
                if flag == "--region" { region = SIMD4(r) } else { protect = SIMD4(r) }
            case "--intensity":
                guard let amount = Float(value), (0.1...2).contains(amount) else { throw invalid }
                intensity = amount
            case "--fps":
                guard let rate = Int(value), (24...60).contains(rate) else { throw invalid }
                fps = rate
            case "--seconds":
                guard let length = Int(value), (2...60).contains(length) else { throw invalid }
                seconds = length
            default: throw invalid
            }
        }
    }
}

// Feed a static, color-managed plate and instanced quads to one GPU pass.
// Phase wraps only when a particle is invisible. Each particle has an integral
// number of lifetimes per movie. No duplicate end frame or crossfade is needed.
private let shader = """
#include <metal_stdlib>
using namespace metal;
struct Settings {
    float4 frame; // dimensions, normalized movie time, length in seconds
    float4 accent;
    float4 region;
    float4 protect;
    uint effect;
};
struct Vertex {
    float4 position [[position]];
    float2 local;
    float4 tint;
    float blur;
    float phase;
    uint plate [[flat]];
};
float random01(uint k) {
    k ^= k >> 16; k *= 0x7feb352du; k ^= k >> 15; k *= 0x846ca68bu; k ^= k >> 16;
    return float(k >> 8) / 16777216.0;
}
vertex Vertex place(uint id [[vertex_id]], uint instance [[instance_id]], constant Settings &s [[buffer(0)]]) {
    float2 corner = float2((id & 1) ? 1 : -1, (id & 2) ? 1 : -1);
    Vertex out = {};
    if (instance == 0) {
        out.plate = 1;
        out.position = float4(corner, 0, 1);
        return out;
    }
    uint i = instance * 12;
    float a = random01(i), b = random01(i+1), c = random01(i+2), d = random01(i+3);
    float z = random01(i+4); // near particles are larger and move faster
    float2 dims = s.frame.xy, span = s.region.zw * dims;
    float unit = min(dims.x, dims.y) / 1080.0;
    float tau = 6.2831853;
    float lifetime;
    switch (s.effect) {
        case 1: lifetime = 13.0 - 7.5*z; break;
        case 2: lifetime = 1.1 - 0.66*z; break;
        case 3: lifetime = 7.0 - 5.0*z; break;
        case 4: lifetime = 15.0 - 9.0*z; break;
        case 5: lifetime = 5.0 - 3.5*z; break;
        default: lifetime = 9.0 - 4.0*z; break;
    }
    float cycles = max(1.0, round(s.frame.w/lifetime));
    float t = fract(s.frame.z*cycles + random01(i+5));
    float wave = tau*(t*c + d);
    float alpha = smoothstep(0.0,0.12,t)*(1.0-smoothstep(0.76,1.0,t));
    float2 center = float2(a,b);
    float2 r;
    float angle = 0;
    float3 color = mix(s.accent.rgb, float3(1), random01(i+6)*0.54);
    float blur = z > 0.86 ? 0.36 : 0.10;
    if (s.effect == 1) { // Petals tumble as their stems swing through the breeze.
        center = float2(a + (t-0.5)*0.22 + 0.047*sin(wave*2), t*1.20 - 0.1 + 0.017*sin(wave*3));
        float size = 3.8 + 11*z*z;
        r = float2(size, size*(0.15 + 0.51*abs(cos(wave*2))));
        angle = 0.55 + 1.3*sin(wave*2) + 0.5*wave;
        color *= 0.91 + 0.09*sin(wave*2);
        alpha *= 0.46 + 0.42*z;
    } else if (s.effect == 2) { // Rain follows a constant wind vector.
        float slope = 0.18 + 0.03*c;
        center = float2(a, t*1.22-0.11);
        center.x -= (center.y-0.5)*slope*span.y/span.x;
        r = float2(0.75 + z*z, 9.0 + 25*z*z);
        angle = atan(slope);
        alpha *= 0.13 + 0.36*z*z;
    } else if (s.effect == 3) { // Embers brighten on release and cool as they rise.
        center = float2(a + 0.12*t + 0.034*sin(wave*3), 1.01 - t*(0.35+b*0.77));
        r = float2(5 + 12*z*z, 10 + 13*z*z);
        angle = 0.25 + 0.25*cos(wave*3);
        alpha *= (1-t*t)*(0.66 + 0.34*cos(wave*5));
    } else if (s.effect == 4) {
        center = float2(a + 0.036*sin(wave*2) - 0.13*(t-0.5), t*1.2-0.1);
        r = float2(1.5 + 6*z*z);
        alpha *= 0.32 + 0.52*z;
    } else if (s.effect == 5) { // Short horizontal glints across a moving surface.
        center += float2(0.01*sin(wave*2), 0.02*t);
        float size = 0.35 + 0.9*b;
        r = float2(8 + 28*z, 0.9 + z)*size*(0.52 + 0.48*sin(t*3.14159));
        alpha *= (0.18+z*0.55)*pow(sin(t*3.14159),2.0);
    } else { // Dust in a shaft of light, with soft near-lens bokeh.
        center += float2(0.03*sin(wave*1.4)+0.026*t, -0.17*t+0.016*cos(wave));
        r = float2(5 + z*z*16);
        alpha *= (0.46 + 0.51*z)*(0.8 + 0.2*cos(wave*2));
    }
    float2 p = corner * max(float2(0.92),r*unit);
    p = float2(p.x*cos(angle)-p.y*sin(angle),p.x*sin(angle)+p.y*cos(angle));
    float2 pos = (s.region.xy + center*s.region.zw + p/dims)*2.0 - 1.0;
    out.position = float4(pos.x, -pos.y, 0, 1);
    out.tint = float4(color, min(1.0, alpha*s.accent.a));
    out.local = corner;
    out.blur = blur;
    out.phase = wave;
    return out;
}
float rectDistance(float2 uv, float4 box, float2 dims) {
    float2 q = (abs(uv - box.xy - box.zw*0.5) - 0.5*box.zw)*dims;
    return length(max(q,0.0)) + min(max(q.x,q.y),0.0);
}
fragment float4 shade(Vertex v [[stage_in]], constant Settings &s [[buffer(0)]], texture2d<float> photo [[texture(0)]]) {
    if (v.plate) return float4(photo.read(uint2(v.position.xy)).rgb,1);
    float2 uv = v.position.xy / s.frame.xy;
    float feather = min(s.frame.x,s.frame.y)*0.045;
    float a = v.tint.a;
    if (any(s.region != float4(0,0,1,1)))
        a *= 1.0 - smoothstep(-feather,0.0,rectDistance(uv,s.region,s.frame.xy));
    if (s.protect.z > 0)
        a *= smoothstep(0.0,feather,rectDistance(uv,s.protect,s.frame.xy));
    float2 p = v.local;
    float r2 = dot(p,p);
    float3 ink = v.tint.rgb;
    if (s.effect == 1) {
        p.y -= 0.15*(1.0-p.x*p.x)*sin(v.phase*2);
        float edge = length(float2(p.x,p.y*(1.1-0.35*p.x)));
        float notch = 0.21*smoothstep(0.36,0.82,p.x)*(1.0-smoothstep(0.0,0.24,abs(p.y)));
        a *= 1.0-smoothstep(0.83-v.blur,0.83+0.28*v.blur,edge+notch);
        ink = mix(ink,float3(1),0.25*(1-p.y));
    } else if (s.effect == 2) {
        a *= exp(-6*p.x*p.x)*(1-p.y*p.y)*(0.73+0.27*p.y);
    } else if (s.effect == 4) {
        a *= 1.0-smoothstep(0.51-v.blur,0.66+v.blur,sqrt(r2));
    } else if (s.effect == 5) {
        a *= exp(-5.0*r2)*(0.88+0.12*cos(11*p.x+v.phase*4));
    } else {
        float core = exp(-78*r2);
        a *= min(1.0,1.4*core + 0.42*exp(-5*r2));
        ink = mix(ink,float3(1),core*0.78);
    }
    return float4(ink*a,a);
}
"""

private struct Settings {
    var frame: SIMD4<Float>
    var accent: SIMD4<Float>
    var region: SIMD4<Float>
    var protect: SIMD4<Float>
    var effect: UInt32
}

private func loadPlate(_ url: URL, device: MTLDevice) throws -> MTLTexture {
    guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
          let image = CGImageSourceCreateThumbnailAtIndex(source, 0, [
              kCGImageSourceCreateThumbnailFromImageAlways: true,
              kCGImageSourceCreateThumbnailWithTransform: true,
              kCGImageSourceThumbnailMaxPixelSize: 2560
          ] as CFDictionary) else { throw Failure("Cannot decode image at \(url.path)") }
    let scale = min(1, 1440.0 / Double(image.height))
    let w = Int(Double(image.width)*scale) & ~1
    let h = Int(Double(image.height)*scale) & ~1
    let flags = CGBitmapInfo.byteOrder32Little.rawValue | CGImageAlphaInfo.premultipliedFirst.rawValue
    guard w >= 32, h >= 32,
          let space = CGColorSpace(name: CGColorSpace.sRGB),
          let bitmap = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8,
                                 bytesPerRow: w*4, space: space, bitmapInfo: flags),
          let pixels = bitmap.data else { throw Failure("Invalid image dimensions") }
    let crop = max(CGFloat(w)/CGFloat(image.width), CGFloat(h)/CGFloat(image.height))
    let size = CGSize(width: CGFloat(image.width)*crop, height: CGFloat(image.height)*crop)
    bitmap.interpolationQuality = .high
    bitmap.draw(image, in: CGRect(x: (CGFloat(w)-size.width)/2, y: (CGFloat(h)-size.height)/2,
                                  width: size.width, height: size.height))
    let descriptor = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm, width: w, height: h, mipmapped: false)
    descriptor.usage = .shaderRead
    guard let texture = device.makeTexture(descriptor: descriptor) else { throw Failure("Image texture failed") }
    withExtendedLifetime(bitmap) {
        texture.replace(region: MTLRegionMake2D(0,0,w,h), mipmapLevel: 0, withBytes: pixels, bytesPerRow: w*4)
    }
    return texture
}

private func render(_ options: Options, to file: URL) async throws {
    guard let device = MTLCreateSystemDefaultDevice(), let queue = device.makeCommandQueue() else {
        throw Failure("Requires a Metal GPU")
    }
    let plate = try loadPlate(options.source, device: device)
    let w = plate.width, h = plate.height
    let library = try await device.makeLibrary(source: shader, options: nil)
    let plan = MTLRenderPipelineDescriptor()
    plan.vertexFunction = library.makeFunction(name: "place")
    plan.fragmentFunction = library.makeFunction(name: "shade")
    let color = plan.colorAttachments[0]!
    color.pixelFormat = .bgra8Unorm
    color.isBlendingEnabled = true
    color.sourceRGBBlendFactor = .one
    color.sourceAlphaBlendFactor = .one
    color.destinationRGBBlendFactor = .oneMinusSourceAlpha
    color.destinationAlphaBlendFactor = .oneMinusSourceAlpha
    let pipeline = try await device.makeRenderPipelineState(descriptor: plan)
    var textureCache: CVMetalTextureCache?
    guard CVMetalTextureCacheCreate(nil, nil, device, nil, &textureCache) == kCVReturnSuccess,
          let cache = textureCache else { throw Failure("Cannot create video textures") }

    let writer = try AVAssetWriter(outputURL: file, fileType: .mp4)
    // The source plate is encoded in sRGB. Tag the transfer curve explicitly
    // to avoid a visible midtone shift when the frame is decoded by macOS.
    let transfer: String
    if #available(macOS 15.0, *) { transfer = AVVideoTransferFunction_IEC_sRGB }
    else { transfer = AVVideoTransferFunction_ITU_R_709_2 }
    let settings: [String: Any] = [
        AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: w, AVVideoHeightKey: h,
        AVVideoEncoderSpecificationKey: [kVTVideoEncoderSpecification_RequireHardwareAcceleratedVideoEncoder as String: true],
        AVVideoColorPropertiesKey: [AVVideoColorPrimariesKey: AVVideoColorPrimaries_ITU_R_709_2,
                                    AVVideoTransferFunctionKey: transfer,
                                    AVVideoYCbCrMatrixKey: AVVideoYCbCrMatrix_ITU_R_709_2],
        AVVideoCompressionPropertiesKey: [
            // Constant quality keeps the static plate stable through the
            // transition from the last predicted frame to the first keyframe.
            AVVideoQualityKey: 0.99,
            AVVideoExpectedSourceFrameRateKey: options.fps,
            AVVideoMaxKeyFrameIntervalKey: options.fps*2,
            AVVideoProfileLevelKey: AVVideoProfileLevelH264HighAutoLevel,
            AVVideoAllowFrameReorderingKey: false
        ]
    ]
    let input = AVAssetWriterInput(mediaType: .video, outputSettings: settings)
    let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: [
        kCVPixelBufferWidthKey as String: w, kCVPixelBufferHeightKey as String: h,
        kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
        kCVPixelBufferMetalCompatibilityKey as String: true,
        kCVPixelBufferIOSurfacePropertiesKey as String: [:] as [String: Any]
    ])
    guard writer.canAdd(input) else { throw Failure("Video encoder configuration unsupported") }
    writer.add(input)
    guard writer.startWriting() else { throw writer.error ?? Failure("Cannot start H.264 encoder") }
    defer { if writer.status == .writing { writer.cancelWriting() } }
    writer.startSession(atSourceTime: .zero)
    guard let pool = adaptor.pixelBufferPool else { throw Failure("Video buffer pool unavailable") }

    let rgb = options.color ?? options.effect.accent
    let tint = SIMD4<Float>(Float(rgb>>16)/255, Float((rgb>>8)&255)/255, Float(rgb&255)/255, min(1.35,sqrt(options.intensity)))
    var uniforms = Settings(frame: SIMD4(Float(w),Float(h),0,Float(options.seconds)), accent: tint,
                            region: options.region, protect: options.protect, effect: UInt32(options.effect.rawValue))
    let count = Int(Float(options.effect.count) * sqrt(options.intensity))
    let frames = options.fps * options.seconds
    let rate = CMTimeScale(options.fps)
    print("Rendering \(options.effect), \(w) × \(h), \(frames) frames at \(options.fps) fps")
    for index in 0..<frames {
        while !input.isReadyForMoreMediaData {
            guard writer.status == .writing else { throw writer.error ?? Failure("Video encoder stopped") }
            try await Task.sleep(for: .milliseconds(2))
        }
        try autoreleasepool {
            var frame: CVPixelBuffer?
            var target: CVMetalTexture?
            guard CVPixelBufferPoolCreatePixelBuffer(nil, pool, &frame) == kCVReturnSuccess, let buffer = frame,
                  CVMetalTextureCacheCreateTextureFromImage(nil, cache, buffer, nil, .bgra8Unorm, w, h, 0, &target) == kCVReturnSuccess,
                  let target, let texture = CVMetalTextureGetTexture(target), let command = queue.makeCommandBuffer()
            else { throw Failure("Failed to allocate frame") }
            let pass = MTLRenderPassDescriptor()
            pass.colorAttachments[0].texture = texture
            pass.colorAttachments[0].loadAction = .clear
            pass.colorAttachments[0].storeAction = .store
            guard let encoder = command.makeRenderCommandEncoder(descriptor: pass) else { throw Failure("Metal encoder failed") }
            uniforms.frame.z = Float(index)/Float(frames)
            encoder.setRenderPipelineState(pipeline)
            encoder.setVertexBytes(&uniforms, length: MemoryLayout<Settings>.stride, index: 0)
            encoder.setFragmentBytes(&uniforms, length: MemoryLayout<Settings>.stride, index: 0)
            encoder.setFragmentTexture(plate, index: 0)
            encoder.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4, instanceCount: count + 1)
            encoder.endEncoding()
            command.commit()
            withExtendedLifetime(target) { command.waitUntilCompleted() }
            if let error = command.error { throw error }
            guard adaptor.append(buffer, withPresentationTime: CMTime(value: Int64(index), timescale: rate)) else {
                throw writer.error ?? Failure("Failed to append frame \(index)")
            }
        }
    }
    writer.endSession(atSourceTime: CMTime(value: Int64(frames), timescale: rate))
    input.markAsFinished()
    await writer.finishWriting()
    guard writer.status == .completed else { throw writer.error ?? Failure("Video could not be finalized") }
}

@main
struct AnimateStill {
    static func main() async {
        if CommandLine.arguments.contains("--help") { print(usage); return }
        do {
            let options = try Options(Array(CommandLine.arguments.dropFirst()))
            let fm = FileManager.default
            let directory = options.target.deletingLastPathComponent()
            try fm.createDirectory(at: directory, withIntermediateDirectories: true)
            let temporary = directory.appendingPathComponent(".\(UUID().uuidString).mp4")
            defer { try? fm.removeItem(at: temporary) }
            try await render(options, to: temporary)
            try fm.moveItem(at: temporary, to: options.target)
            print("Wrote \(options.target.path)")
        } catch {
            FileHandle.standardError.write(Data(("animate-still: \(error.localizedDescription)\n").utf8))
            exit(1)
        }
    }
}
