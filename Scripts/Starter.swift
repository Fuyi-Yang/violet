// Offline artwork for Violet. Run Scripts/Starter.sh from the project root.
import AppKit
import AVFoundation
import Metal
import VideoToolbox

let width = 2560, height = 1440, fps: Int32 = 30, frames = 360
let device = MTLCreateSystemDefaultDevice()!
let queue = device.makeCommandQueue()!
let output = URL(fileURLWithPath: "Resources/Themes", isDirectory: true)
let scratch = URL(fileURLWithPath: ".build/starters", isDirectory: true)

struct Dice {
    var state: UInt64 = 654789
    mutating func next(_ a: Double, _ b: Double) -> Double {
        state = 6364136223846793005 &* state &+ 1442695040888963407
        return a + (b-a) * Double(state >> 32) / Double(UInt32.max)
    }
}

// Paint the terrain silhouettes into one texture array, once per movie.
// The shader supplies the light, atmospheric perspective and moving elements.
final class Terrain {
    let c = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8,
                      bytesPerRow: width, space: CGColorSpaceCreateDeviceGray(), bitmapInfo: 0)!
    var dice = Dice()
    let masks: MTLTexture
    init() {
        let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat:.r8Unorm, width: width, height: height, mipmapped: false)
        d.textureType = .type2DArray
        d.arrayLength = 6
        masks = device.makeTexture(descriptor:d)!
        c.translateBy(x: 0, y: CGFloat(height))
        c.scaleBy(x: 1.6, y: -1.6)
        clear()
    }
    func clear() {
        c.setFillColor(gray: 0, alpha: 1)
        c.fill(CGRect(x: 0, y: 0, width: 1600, height: 900))
        c.setFillColor(gray: 1, alpha: 1)
        c.setStrokeColor(gray: 1, alpha: 1)
    }
    func finish(_ index: Int) {
        masks.replace(region:MTLRegionMake2D(0,0,width,height), mipmapLevel:0, slice:index, withBytes:c.data!,
                      bytesPerRow:width, bytesPerImage:width*height)
        clear()
    }
    func polygon(_ p: [(Double,Double)]) {
        c.addLines(between: p.map { CGPoint(x:$0.0, y:$0.1) })
        c.closePath()
        c.fillPath()
    }
    func line(_ x:Double,_ y:Double, _ ex:Double,_ ey:Double,_ w:Double) {
        c.setLineWidth(w)
        c.move(to:CGPoint(x:x,y:y))
        c.addLine(to:CGPoint(x:ex,y:ey))
        c.strokePath()
    }
    func rect(_ x:Double,_ y:Double,_ w:Double,_ h:Double) {
        c.fill(CGRect(x:x,y:y,width:w,height:h))
    }
    func fir(_ x: Double, _ base: Double, _ size: Double) {
        let lean = dice.next(-0.05,0.05) * size
        let top = base-size
        let reach = dice.next(0.082,0.18)
        polygon([(x+lean,top),(x-0.011*size,base+4),(x+0.011*size,base+4)])
        let count = max(6,Int(pow(size,0.67)))
        for side:Double in [-1,1] {
            for i in 1...count {
                let t = Double(i) / Double(count)
                let ax = x+lean*(1-t)
                let y = top + size*t*0.84
                let length = side*size*reach*pow(t,0.76)*dice.next(0.55,1.15)
                let drop = abs(length)*dice.next(0.25,0.72)
                let spread = 1.4*size/Double(count)
                var p = [(ax,y-spread*0.82), (ax+length*0.25,y+drop*0.14-spread*0.46)]
                let n = max(2, Int(abs(length)/2.5))
                for j in 1..<n {
                    let f = Double(j)/Double(n)
                    p += [(ax+length*f,y+drop*f-spread*dice.next(0.12,0.56))]
                }
                p.append((ax+length,y+drop*0.93))
                for j in (1..<n).reversed() {
                    let f = Double(j)/Double(n)
                    p += [(ax+length*f,y+drop*f+spread*dice.next(0.32,0.87)),
                          (ax+length*f*0.86,y+drop*f+spread*0.2)]
                }
                p += [(ax,y+spread)]
                polygon(p)
            }
        }
    }
    func ridge(_ pts: [(Double,Double)], rough: Double, base: Double = 910, forest: Double = 0) {
        var edge: [(Double,Double)] = []
        func divide(_ p: (Double,Double), _ q: (Double,Double)) {
            let length = q.0-p.0
            guard length>1.9 else {edge.append(p); return}
            let f = dice.next(0.34,0.66)
            let m = (p.0+length*f,p.1+(q.1-p.1)*f + pow(length,0.74)*rough*dice.next(-1,1))
            divide(p,m)
            divide(m,q)
        }
        for (p,q) in zip(pts,pts.dropFirst()) { divide(p,q) }
        let end = pts.last!
        polygon(edge + [end,(end.0,base),(pts[0].0,base)])
        guard forest>0 else {return}
        var next = -10.0
        for (x,y) in edge where x>next {
            fir(x, y+forest*0.17, forest*dice.next(0.32,1.35))
            next = x+forest*dice.next(0.018,0.093)
        }
    }
    func lighthouse(_ x: Double,_ y: Double) {
        c.saveGState()
        c.translateBy(x:x,y:y)
        polygon([(-14,2),(-8,-79),(8,-79),(14,2)])
        polygon([(-14,-83),(-9,-74),(9,-74),(14,-83)])
        rect(-14,-84,28,2)
        for i in stride(from:-13,through:13,by:2) { rect(Double(i),-89,0.7,6) }
        rect(-14,-89,28,0.8)
        for i in stride(from:-8,through:8,by:4) { rect(Double(i),-99,0.9,16) }
        polygon([(-11,-98),(0,-107),(11,-98)])
        rect(-1,-115,1.3,11)
        rect(-43,-16,34,19)
        rect(-39,-27,4,10)
        polygon([(-48,-15),(-39,-23),(-13,-23),(-5,-15)])
        c.setFillColor(gray:0,alpha:1)
        for h:Double in [-60,-42,-24] {rect(2,h,2,5)}
        for u:Double in [-39,-29,-19] {rect(u,-12,3,5)}
        c.restoreGState()
    }
    func birds(_ x:Double, _ y:Double) {
        for (dx,dy,s) in [(0.0,0.0,1.0),(32,-14,0.7),(55,-22,0.47),(-16,-16,0.5),(-44,-4,0.36)] {
            c.saveGState()
            c.translateBy(x:x+dx,y:y+dy)
            c.scaleBy(x:s,y:s)
            c.rotate(by:dice.next(-0.38,0.36))
            c.move(to:CGPoint(x:-12,y:-3))
            c.addQuadCurve(to:CGPoint(x:0,y:-1.5),control:CGPoint(x:-7,y:-5))
            c.addQuadCurve(to:CGPoint(x:11,y:-6),control:CGPoint(x:2,y:-6))
            c.addQuadCurve(to:CGPoint(x:0,y:1),control:CGPoint(x:4,y:-5))
            c.addQuadCurve(to:CGPoint(x:-12,y:-3),control:CGPoint(x:-6,y:-3.5))
            c.fillPath()
            c.restoreGState()
        }
    }
    func coast() {
        ridge([(-1,485),(123,416),(362,462),(503,441),(652,466),(797,508),(901,522)],rough:0.47,base:522)
        ridge([(1118,522),(1248,478),(1346,460),(1479,421),(1603,443)],rough:0.52,base:522)
        finish(0)
        ridge([(-1,378),(119,400),(223,441),(336,449),(404,479),(588,503),(636,525),(727,536)],rough:0.44,base:537)
        ridge([(1186,536),(1267,502),(1340,496),(1520,445),(1601,450)],rough:0.58,base:537)
        finish(1)
        ridge([(1302,571),(1356,549),(1378,501),(1420,492),(1490,452),(1560,448),(1601,404)],rough:0.62,base:572,forest:13)
        ridge([(1168,566),(1215,556),(1222,540),(1246,542),(1254,559),(1281,566)],rough:0.42,base:567)
        finish(2)
        lighthouse(306,408)
        ridge([(-1,329),(69,344),(179,398),(251,396),(320,399),(359,409),(373,437),(384,495),(410,535),(456,562),(480,605),(515,618)],rough:0.47,base:619)
        ridge([(-1,292),(65,353),(141,382),(243,405)],rough:0.4,base:425,forest:46)
        ridge([(527,613),(551,600),(576,604),(595,612)],rough:0.45,base:614)
        finish(3)
        birds(696,337)
        finish(4)
        ridge([(-2,608),(49,636),(169,671),(228,731),(339,747),(441,805),(537,853),(616,910)],rough:0.85,forest:38)
        ridge([(1095,912),(1281,858),(1383,803),(1455,797),(1513,751),(1602,715)],rough:0.74,forest:29)
        for (x,y,s) in [(50.0,895.0,370.0),(147,880,232),(248,920,190),(1552,870,204),(1491,890,130)] { fir(x,y,s) }
        finish(5)
    }
    func jade() {
        ridge([(-1,338),(149,273),(229,284),(386,355),(518,374),(633,463),(783,398),(898,363),(959,280),(1090,325),(1179,239),(1340,316),(1602,190)],rough:0.97)
        finish(0)
        ridge([(-1,321),(107,302),(239,376),(371,394),(492,487),(678,547),(799,513),(904,432),(1108,371),(1213,296),(1340,371),(1602,222)],rough:0.73,forest:8)
        finish(1)
        ridge([(-1,254),(138,319),(241,476),(393,525),(514,559),(600,656),(713,679),(888,555),(1022,519),(1098,458),(1200,446),(1365,358),(1490,254),(1601,313)],rough:0.62,forest:18)
        finish(2)
        ridge([(-1,355),(107,467),(194,525),(314,555),(487,671),(582,720),(767,735),(953,637),(1104,568),(1301,535),(1434,394),(1602,390)],rough:0.73,forest:39)
        finish(3)
        ridge([(-1,482),(114,515),(233,618),(421,682),(506,752),(824,837),(1014,731),(1240,690),(1467,559),(1601,481)],rough:0.56,forest:79)
        finish(4)
        ridge([(-1,595),(57,660),(172,673),(318,771),(512,840),(707,951),(990,879),(1200,847),(1392,705),(1551,670),(1601,610)],rough:0.61,forest:143)
        for (x,y,s) in [(26.0,756.0,516.0),(96,755,352),(212,842,442),(255,840,253),(318,854,222),(377,897,204),(531,927,182),(1349,866,263),(1413,824,417),(1517,800,505),(1584,802,628)] { fir(x,y,s) }
        finish(5)
    }
}

let source = try String(contentsOfFile:"Scripts/Starter.metal",encoding:.utf8)
let lib = try device.makeLibrary(source:source,options:nil)
let kernels = try ["coast","jade"].map { try device.makeComputePipelineState(function:lib.makeFunction(name:$0)!) }
let poolAttributes:[String:Any] = [
    kCVPixelBufferPixelFormatTypeKey as String: Int(kCVPixelFormatType_32BGRA),
    kCVPixelBufferWidthKey as String: width, kCVPixelBufferHeightKey as String: height,
    kCVPixelBufferMetalCompatibilityKey as String:true, kCVPixelBufferIOSurfacePropertiesKey as String:[:]
]
var cache: CVMetalTextureCache?
precondition(CVMetalTextureCacheCreate(nil,nil,device,nil,&cache) == kCVReturnSuccess)

@MainActor func draw(_ buffer: CVPixelBuffer, fraction: Float, index: Int, terrain: Terrain) {
    var cv: CVMetalTexture?
    precondition(CVMetalTextureCacheCreateTextureFromImage(nil,cache!,buffer,nil,.bgra8Unorm,width,height,0,&cv) == kCVReturnSuccess)
    let target = CVMetalTextureGetTexture(cv!)!
    let cmd = queue.makeCommandBuffer()!
    let enc = cmd.makeComputeCommandEncoder()!
    enc.setComputePipelineState(kernels[index])
    enc.setTexture(target,index:0)
    enc.setTexture(terrain.masks,index:1)
    var f=fraction
    enc.setBytes(&f,length:4,index:0)
    enc.dispatchThreads(MTLSize(width:width,height:height,depth:1),threadsPerThreadgroup:MTLSize(width:16,height:16,depth:1))
    enc.endEncoding()
    cmd.commit()
    cmd.waitUntilCompleted()
    withExtendedLifetime(cv) {}
    precondition(cmd.status == .completed)
}

func still(_ pixel:CVPixelBuffer, name:String) throws {
    let ci = CIImage(cvPixelBuffer:pixel)
    let ctx = CIContext(mtlDevice:device)
    let small = ci.transformed(by:CGAffineTransform(scaleX:0.5,y:0.5))
    try ctx.writePNGRepresentation(of:small,to:scratch.appendingPathComponent(name+".png"),format:.RGBA8,colorSpace:CGColorSpace(name:CGColorSpace.sRGB)!)
}

@MainActor func render(index:Int, name:String, preview:Bool) async throws {
    let terrain = Terrain()
    if index==0 {terrain.coast()} else {terrain.jade()}
    if preview {
        var pix:CVPixelBuffer?
        precondition(CVPixelBufferCreate(nil,width,height,kCVPixelFormatType_32BGRA,poolAttributes as CFDictionary,&pix) == kCVReturnSuccess)
        for f in [0,120,240] {
            draw(pix!,fraction:Float(f)/Float(frames),index:index,terrain:terrain)
            try still(pix!,name:"\(name)-\(f)")
        }
        return
    }
    let target = scratch.appendingPathComponent(name+".mp4")
    if FileManager.default.fileExists(atPath:target.path){try FileManager.default.removeItem(at:target)}
    let writer = try AVAssetWriter(outputURL:target,fileType:.mp4)
    let props: [String:Any] = [
        AVVideoQualityKey: 0.87,
        AVVideoExpectedSourceFrameRateKey:Int(fps),
        AVVideoMaxKeyFrameIntervalKey:120,
        AVVideoProfileLevelKey:AVVideoProfileLevelH264HighAutoLevel
    ]
    let settings:[String:Any] = [
        AVVideoCodecKey:AVVideoCodecType.h264,AVVideoWidthKey:width,AVVideoHeightKey:height,
        AVVideoCompressionPropertiesKey:props,
        AVVideoColorPropertiesKey:[AVVideoColorPrimariesKey:AVVideoColorPrimaries_ITU_R_709_2,AVVideoTransferFunctionKey:AVVideoTransferFunction_ITU_R_709_2,AVVideoYCbCrMatrixKey:AVVideoYCbCrMatrix_ITU_R_709_2]
    ]
    let input=AVAssetWriterInput(mediaType:.video,outputSettings:settings)
    let adapter=AVAssetWriterInputPixelBufferAdaptor(assetWriterInput:input,sourcePixelBufferAttributes:poolAttributes)
    input.expectsMediaDataInRealTime=false
    writer.add(input)
    guard writer.startWriting() else { throw writer.error! }
    writer.startSession(atSourceTime:.zero)
    for i in 0..<frames {
        while !input.isReadyForMoreMediaData {
            if let error=writer.error {throw error}
            try await Task.sleep(nanoseconds:2_000_000)
        }
        try autoreleasepool {
            var pix:CVPixelBuffer?
            guard CVPixelBufferPoolCreatePixelBuffer(nil,adapter.pixelBufferPool!,&pix)==kCVReturnSuccess else {throw CocoaError(.fileWriteUnknown)}
            draw(pix!,fraction:Float(i)/Float(frames),index:index,terrain:terrain)
            guard adapter.append(pix!,withPresentationTime:CMTime(value:Int64(i),timescale:fps)) else {throw writer.error ?? CocoaError(.fileWriteUnknown)}
        }
    }
    input.markAsFinished()
    writer.endSession(atSourceTime:CMTime(value:Int64(frames),timescale:fps))
    await writer.finishWriting()
    if let error = writer.error { throw error }
    let url=output.appendingPathComponent(name+".mp4")
    if FileManager.default.fileExists(atPath:url.path) {
        _ = try FileManager.default.replaceItemAt(url, withItemAt:target)
    } else {try FileManager.default.moveItem(at:target,to:url)}
    print("Wrote",url.path)
}
let preview=CommandLine.arguments.contains("--preview")
try await render(index:0,name:"ember-coast",preview:preview)
try await render(index:1,name:"jade-mist",preview:preview)
