// Generates FRAME's cinema test reel: a 20-second 1280×720 H.264/AAC clip made entirely by this
// script, so FRAME owns every frame and sample and may ship it.
//
// What it shows, for testing the virtual cinema:
// - A running timecode, so continuity across seat changes is visible.
// - A white flash at the bottom with a beep at the start of every second, for audio/video sync.
//   Beeps alternate left (even seconds) and right (odd seconds), with an arrow on screen, for stereo.
// - LEFT / RIGHT / TOP labels and a border at the edges, so a mirrored or flipped picture shows.
// - Colour bars for the first 3 seconds, a bright scene at 10–13 s and a dark scene at 14–16 s,
//   for testing screen-driven lighting.
//
// Usage: swift tools/cinema-sample/make_reel.swift FRAMETests/Resources/frame_test_reel.mp4 (a test fixture; the app doesn't ship it)

import AVFoundation
import CoreGraphics
import CoreText
import Foundation

let outputURL = URL(fileURLWithPath: CommandLine.arguments.dropFirst().first ?? "frame_test_reel.mp4")
try? FileManager.default.removeItem(at: outputURL)

let width = 1280
let height = 720
let fps: Int32 = 24
let seconds = 20
let frameCount = Int(fps) * seconds
let sampleRate = 48_000
let sampleCount = sampleRate * seconds

let writer = try AVAssetWriter(outputURL: outputURL, fileType: .mp4)
let videoInput = AVAssetWriterInput(mediaType: .video, outputSettings: [
    AVVideoCodecKey: AVVideoCodecType.h264,
    AVVideoWidthKey: width,
    AVVideoHeightKey: height,
    AVVideoCompressionPropertiesKey: [
        AVVideoAverageBitRateKey: 1_600_000,
        AVVideoProfileLevelKey: AVVideoProfileLevelH264HighAutoLevel,
        AVVideoMaxKeyFrameIntervalKey: Int(fps),
    ],
])
videoInput.expectsMediaDataInRealTime = false
let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: videoInput, sourcePixelBufferAttributes: [
    kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
    kCVPixelBufferWidthKey as String: width,
    kCVPixelBufferHeightKey as String: height,
])
let audioInput = AVAssetWriterInput(mediaType: .audio, outputSettings: [
    AVFormatIDKey: kAudioFormatMPEG4AAC,
    AVSampleRateKey: sampleRate,
    AVNumberOfChannelsKey: 2,
    AVEncoderBitRateKey: 128_000,
])
audioInput.expectsMediaDataInRealTime = false
writer.add(videoInput)
writer.add(audioInput)
guard writer.startWriting() else { fatalError("Couldn't start writing: \(String(describing: writer.error))") }
writer.startSession(atSourceTime: .zero)

// MARK: Picture

let colorSpace = CGColorSpace(name: CGColorSpace.sRGB)!

func color(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, _ a: CGFloat = 1) -> CGColor {
    CGColor(colorSpace: colorSpace, components: [r, g, b, a])!
}

func drawText(_ text: String, in context: CGContext, size: CGFloat, weight: CGFloat = 0, at point: CGPoint, alignment: CGFloat = 0.5, color textColor: CGColor) {
    let font = CTFontCreateWithName("Helvetica Neue" as CFString, size, nil)
    let traits: [CFString: Any] = [kCTFontWeightTrait: weight]
    let descriptor = CTFontDescriptorCreateWithAttributes([kCTFontTraitsAttribute: traits, kCTFontFamilyNameAttribute: "Helvetica Neue"] as CFDictionary)
    let weighted = CTFontCreateWithFontDescriptor(descriptor, size, nil)
    let attributes: [NSAttributedString.Key: Any] = [
        NSAttributedString.Key(kCTFontAttributeName as String): weight == 0 ? font : weighted,
        NSAttributedString.Key(kCTForegroundColorAttributeName as String): textColor,
    ]
    let line = CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: attributes))
    let bounds = CTLineGetBoundsWithOptions(line, .useOpticalBounds)
    context.textPosition = CGPoint(x: point.x - bounds.width * alignment, y: point.y)
    CTLineDraw(line, context)
}

func drawFrame(_ index: Int, into buffer: CVPixelBuffer) {
    CVPixelBufferLockBaseAddress(buffer, [])
    defer { CVPixelBufferUnlockBaseAddress(buffer, []) }
    guard let context = CGContext(
        data: CVPixelBufferGetBaseAddress(buffer),
        width: width, height: height, bitsPerComponent: 8,
        bytesPerRow: CVPixelBufferGetBytesPerRow(buffer), space: colorSpace,
        bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue
    ) else { return }

    let t = Double(index) / Double(fps)
    let second = Int(t)
    let w = CGFloat(width), h = CGFloat(height)

    // Background: a slow warm-to-cool gradient sweep; a bright scene at 10–13 s, a dark one at 14–16 s.
    let bright = (10..<13).contains(second)
    let dark = (14..<16).contains(second)
    let hue = (t / Double(seconds)) * 0.75
    func sweep(_ offset: Double) -> CGColor {
        let phase = 2 * Double.pi * (hue + offset)
        let r = 0.45 + 0.35 * cos(phase), g = 0.3 + 0.25 * cos(phase - 2.1), b = 0.4 + 0.35 * cos(phase + 2.1)
        let scale = bright ? 2.0 : (dark ? 0.12 : 0.55)
        return color(CGFloat(min(1, r * scale)), CGFloat(min(1, g * scale)), CGFloat(min(1, b * scale)))
    }
    let gradient = CGGradient(colorsSpace: colorSpace, colors: [sweep(0), sweep(0.18)] as CFArray, locations: [0, 1])!
    let drift = CGFloat(sin(t * 0.6)) * w * 0.25
    context.drawLinearGradient(gradient, start: CGPoint(x: drift, y: 0), end: CGPoint(x: w + drift, y: h), options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])

    // Colour bars for the first 3 seconds.
    if second < 3 {
        let bars: [CGColor] = [color(0.75, 0.75, 0.75), color(0.75, 0.75, 0), color(0, 0.75, 0.75), color(0, 0.75, 0), color(0.75, 0, 0.75), color(0.75, 0, 0), color(0, 0, 0.75)]
        let barWidth = w / CGFloat(bars.count)
        for (i, bar) in bars.enumerated() {
            context.setFillColor(bar)
            context.fill(CGRect(x: CGFloat(i) * barWidth, y: h * 0.62, width: barWidth + 1, height: h * 0.3))
        }
    }

    // Border and edge labels.
    let ink = dark ? color(0.85, 0.85, 0.85) : (bright ? color(0.08, 0.08, 0.1) : color(1, 1, 1))
    context.setStrokeColor(ink)
    context.setLineWidth(6)
    context.stroke(CGRect(x: 3, y: 3, width: w - 6, height: h - 6))
    drawText("◀ LEFT", in: context, size: 34, weight: 0.4, at: CGPoint(x: 34, y: h / 2 - 12), alignment: 0, color: ink)
    drawText("RIGHT ▶", in: context, size: 34, weight: 0.4, at: CGPoint(x: w - 34, y: h / 2 - 12), alignment: 1, color: ink)
    drawText("TOP", in: context, size: 28, weight: 0.4, at: CGPoint(x: w / 2, y: h - 56), color: ink)

    // Title and timecode.
    drawText("FRAME", in: context, size: 120, weight: 0.5, at: CGPoint(x: w / 2, y: h / 2 + 20), color: ink)
    drawText("Virtual cinema test reel · made by FRAME", in: context, size: 30, at: CGPoint(x: w / 2, y: h / 2 - 34), color: ink)
    let timecode = String(format: "00:%02d.%02d", second, index % Int(fps))
    drawText(timecode, in: context, size: 64, weight: 0.3, at: CGPoint(x: w / 2, y: 120), color: ink)
    drawText(second % 2 == 0 ? "◀ beep" : "beep ▶", in: context, size: 26, at: CGPoint(x: w / 2, y: 82), color: ink)

    // A white flash at the start of every second, in step with the beep.
    if index % Int(fps) < 3 {
        context.setFillColor(color(1, 1, 1))
        context.fill(CGRect(x: 0, y: 0, width: w, height: 44))
    }
}

// MARK: Sound

var audioFormat: CMAudioFormatDescription?
var streamDescription = AudioStreamBasicDescription(
    mSampleRate: Float64(sampleRate), mFormatID: kAudioFormatLinearPCM,
    mFormatFlags: kAudioFormatFlagIsFloat | kAudioFormatFlagIsPacked,
    mBytesPerPacket: 8, mFramesPerPacket: 1, mBytesPerFrame: 8, mChannelsPerFrame: 2, mBitsPerChannel: 32, mReserved: 0
)
CMAudioFormatDescriptionCreate(allocator: kCFAllocatorDefault, asbd: &streamDescription, layoutSize: 0, layout: nil, magicCookieSize: 0, magicCookie: nil, extensions: nil, formatDescriptionOut: &audioFormat)

func sample(_ i: Int) -> (Float, Float) {
    let t = Double(i) / Double(sampleRate)
    let second = Int(t)
    let inSecond = t - Double(second)
    // A soft low pad under everything.
    var pad = 0.05 * (sin(2 * .pi * 110 * t) + 0.7 * sin(2 * .pi * 164.81 * t)) * (0.75 + 0.25 * sin(2 * .pi * 0.25 * t))
    // Fade in and out.
    let fade = min(1, t / 0.5, (Double(seconds) - t) / 0.5)
    pad *= max(0, fade)
    // A 100 ms beep at the start of every second, left on even seconds and right on odd ones.
    var beep = 0.0
    if inSecond < 0.1 {
        beep = 0.25 * sin(.pi * inSecond / 0.1) * sin(2 * .pi * 1000 * t)
    }
    let left = pad + (second % 2 == 0 ? beep : 0)
    let right = pad + (second % 2 == 1 ? beep : 0)
    return (Float(left), Float(right))
}

func audioBuffer(start: Int, count: Int) -> CMSampleBuffer? {
    var samples = [Float](repeating: 0, count: count * 2)
    for frame in 0..<count {
        let (l, r) = sample(start + frame)
        samples[frame * 2] = l
        samples[frame * 2 + 1] = r
    }
    let byteCount = count * 8
    var block: CMBlockBuffer?
    guard CMBlockBufferCreateWithMemoryBlock(allocator: kCFAllocatorDefault, memoryBlock: nil, blockLength: byteCount, blockAllocator: kCFAllocatorDefault, customBlockSource: nil, offsetToData: 0, dataLength: byteCount, flags: 0, blockBufferOut: &block) == noErr, let block else { return nil }
    samples.withUnsafeBytes { bytes in
        _ = CMBlockBufferReplaceDataBytes(with: bytes.baseAddress!, blockBuffer: block, offsetIntoDestination: 0, dataLength: byteCount)
    }
    var buffer: CMSampleBuffer?
    CMAudioSampleBufferCreateReadyWithPacketDescriptions(allocator: kCFAllocatorDefault, dataBuffer: block, formatDescription: audioFormat!, sampleCount: count, presentationTimeStamp: CMTime(value: CMTimeValue(start), timescale: CMTimeScale(sampleRate)), packetDescriptions: nil, sampleBufferOut: &buffer)
    return buffer
}

// MARK: Write

let group = DispatchGroup()
var nextFrame = 0
var nextSample = 0

group.enter()
videoInput.requestMediaDataWhenReady(on: DispatchQueue(label: "video")) {
    while videoInput.isReadyForMoreMediaData {
        guard nextFrame < frameCount else {
            videoInput.markAsFinished()
            group.leave()
            return
        }
        var pixelBuffer: CVPixelBuffer?
        CVPixelBufferPoolCreatePixelBuffer(nil, adaptor.pixelBufferPool!, &pixelBuffer)
        guard let pixelBuffer else { fatalError("No pixel buffer") }
        drawFrame(nextFrame, into: pixelBuffer)
        adaptor.append(pixelBuffer, withPresentationTime: CMTime(value: CMTimeValue(nextFrame), timescale: fps))
        nextFrame += 1
    }
}

group.enter()
audioInput.requestMediaDataWhenReady(on: DispatchQueue(label: "audio")) {
    while audioInput.isReadyForMoreMediaData {
        guard nextSample < sampleCount else {
            audioInput.markAsFinished()
            group.leave()
            return
        }
        let count = min(4096, sampleCount - nextSample)
        if let buffer = audioBuffer(start: nextSample, count: count) {
            audioInput.append(buffer)
        }
        nextSample += count
    }
}

group.wait()
let done = DispatchSemaphore(value: 0)
writer.finishWriting { done.signal() }
done.wait()
if writer.status == .completed {
    let size = (try? FileManager.default.attributesOfItem(atPath: outputURL.path)[.size] as? Int) ?? 0
    print("Wrote \(outputURL.path) (\(size / 1024) KB, \(seconds) s, \(width)×\(height) @ \(fps) fps)")
} else {
    print("Failed: \(String(describing: writer.error))")
    exit(1)
}
