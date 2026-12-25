// Draws the FRAME wordmark for the launch screen, matching FrameWordmark.swift at size 22.
//   swift tools/launch-mark/make_launch_mark.swift FRAME/Resources/Assets.xcassets/LaunchMark.imageset
import AppKit
import SwiftUI

struct Corners: Shape {
    var length: CGFloat
    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: rect.minX, y: rect.minY + length))
        path.addLine(to: CGPoint(x: rect.minX, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.minX + length, y: rect.minY))
        path.move(to: CGPoint(x: rect.maxX - length, y: rect.maxY))
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY - length))
        return path
    }
}

struct Mark: View {
    let size: CGFloat = 22
    var body: some View {
        Text("FRAME")
            .font(.system(size: size, weight: .medium, design: .serif))
            .tracking(size * 0.42)
            .padding(.leading, size * 0.42)
            .padding(.horizontal, size * 0.5)
            .padding(.vertical, size * 0.32)
            .foregroundStyle(Color(.sRGB, red: 0xF4 / 255, green: 0xF2 / 255, blue: 0xEE / 255))
            .overlay {
                Corners(length: size * 0.55)
                    .stroke(Color(.sRGB, red: 0xEA / 255, green: 0x7C / 255, blue: 0x8F / 255),
                            style: StrokeStyle(lineWidth: max(1, size * 0.075), lineCap: .square))
            }
            .padding(2)
    }
}

@MainActor func render() throws {
    let folder = URL(fileURLWithPath: CommandLine.arguments[1])
    for scale in [2, 3] {
        let renderer = ImageRenderer(content: Mark())
        renderer.scale = CGFloat(scale)
        guard let image = renderer.cgImage,
              let png = NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]) else { fatalError("Couldn't draw") }
        try png.write(to: folder.appending(path: "LaunchMark@\(scale)x.png"))
        print(scale, image.width, image.height)
    }
}
try MainActor.assumeIsolated { try render() }
