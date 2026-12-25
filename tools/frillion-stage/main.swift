import AppKit
import Metal
import MetalKit
import simd

// Offscreen renders of the stage on the Mac: render <name> <seconds> <out.png> [scale] [width height]
let args = CommandLine.arguments
let device = MTLCreateSystemDefaultDevice()!
let renderer = try StageRenderer(device: device)
if let art = ProcessInfo.processInfo.environment["ART"] { renderer.artwork = try MTKTextureLoader(device: device).newTexture(URL: URL(fileURLWithPath: art), options: [.SRGB: true]) }
let list = args[1].split(separator: ",").map(String.init)
let out = args[2], scale = args.count > 3 ? Double(args[3])! : 2
let size = args.count > 5 ? CGSize(width: Double(args[4])!, height: Double(args[5])!) : CGSize(width: 390, height: 844)
var images: [CGImage] = []
for item in list {
    let start = Date()
    images.append(renderer.image(DevScenes.frame(item, size: size), pixelScale: scale)!)
    FileHandle.standardError.write("\(item): \(Int(Date().timeIntervalSince(start) * 1000)) ms\n".data(using: .utf8)!)
}
let w = images.reduce(0) { $0 + $1.width }, h = images[0].height
let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
var x = 0
for i in images { ctx.draw(i, in: CGRect(x: x, y: 0, width: i.width, height: i.height)); x += i.width }
try NSBitmapImageRep(cgImage: ctx.makeImage()!).representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: out))
