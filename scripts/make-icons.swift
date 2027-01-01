// Builds the macOS icon files from the logo artwork.
//
// Usage: swift scripts/make-icons.swift Resources/Logo/volumesplit-logo.png Resources
//
// Produces in the output folder:
//   AppIcon.png          1024 x 1024, the artwork at 824 x 824 with a soft shadow, the macOS icon grid
//   MenuBarIcon.png      18 x 18, black shape on a transparent background (macOS tints it)
//   MenuBarIcon@2x.png   36 x 36
// The menu bar shape is the white drawing of the logo, cut out of its dark background.
import AppKit

let arguments = CommandLine.arguments
guard arguments.count == 3 else {
    FileHandle.standardError.write(Data("usage: make-icons.swift <logo.png> <output folder>\n".utf8))
    exit(2)
}
let outputFolder = arguments[2]

guard let image = NSImage(contentsOfFile: arguments[1]),
      let logo = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else {
    FileHandle.standardError.write(Data("cannot read \(arguments[1])\n".utf8))
    exit(1)
}

let colorSpace = CGColorSpace(name: CGColorSpace.sRGB)!
let bitmapInfo = CGImageAlphaInfo.premultipliedLast.rawValue

func makeContext(_ size: Int) -> CGContext {
    let context = CGContext(
        data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: 0,
        space: colorSpace, bitmapInfo: bitmapInfo
    )!
    context.interpolationQuality = .high
    return context
}

func writePNG(_ context: CGContext, _ name: String) {
    let representation = NSBitmapImageRep(cgImage: context.makeImage()!)
    let data = representation.representation(using: .png, properties: [:])!
    try! data.write(to: URL(fileURLWithPath: outputFolder).appendingPathComponent(name))
    print("wrote \(name)")
}

// 1. Application icon: the artwork at 824 px in a 1024 px canvas, with a soft shadow.
let icon = makeContext(1024)
icon.setShadow(offset: CGSize(width: 0, height: -12), blur: 24, color: CGColor(gray: 0, alpha: 0.35))
icon.draw(logo, in: CGRect(x: 100, y: 100, width: 824, height: 824))
writePNG(icon, "AppIcon.png")

// 2. Menu bar icon: the white drawing only. Crop around it, then turn brightness into opacity.
let drawing = CGRect(x: 190, y: 206, width: 644, height: 612)   // pixel coordinates, origin top left
let cropped = logo.cropping(to: drawing)!

func menuBarIcon(size: Int, name: String) {
    // Draw the drawing at high resolution first, then convert brightness to opacity.
    let work = size * 8
    let source = makeContext(work)
    let fit = CGFloat(work) * 0.86
    let height = fit * drawing.height / drawing.width
    source.draw(cropped, in: CGRect(
        x: (CGFloat(work) - fit) / 2, y: (CGFloat(work) - height) / 2, width: fit, height: height
    ))
    let pixels = source.data!.bindMemory(to: UInt8.self, capacity: work * work * 4)
    let stride = source.bytesPerRow
    for y in 0..<work {
        for x in 0..<work {
            let offset = y * stride + x * 4
            let luma = (0.299 * Double(pixels[offset]) + 0.587 * Double(pixels[offset + 1])
                + 0.114 * Double(pixels[offset + 2])) / 255
            let alpha = min(max((luma - 0.25) / 0.6, 0), 1)
            // Black, premultiplied: only the opacity carries the shape.
            pixels[offset] = 0
            pixels[offset + 1] = 0
            pixels[offset + 2] = 0
            pixels[offset + 3] = UInt8(alpha * 255)
        }
    }
    let target = makeContext(size)
    target.draw(source.makeImage()!, in: CGRect(x: 0, y: 0, width: size, height: size))
    writePNG(target, name)
}
menuBarIcon(size: 18, name: "MenuBarIcon.png")
menuBarIcon(size: 36, name: "MenuBarIcon@2x.png")
