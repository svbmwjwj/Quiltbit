// Draws the document icons of Quiltbit from the layers of the app icon,
// dist/mac/AppIcon.icon, into document-icons.xcassets:
//   torrent-document   a .torrent file: the app icon's staircase in full color.
//   incomplete-data    an unfinished file: only the bottom row has its color,
//                      the tiles above it are still gray.
//
// Usage: swift dist/mac/document-icons/make-document-icons.swift
//
// The images are background fills (UTTypeIconBackgroundName in Info.plist):
// macOS masks them to its own page shape and adds the folded corner and the
// shadow. Run this again when the app icon changes, and commit the images.
import AppKit
import CoreImage

typealias RGB = (Int, Int, Int)

let here = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
let layers = here.appendingPathComponent("../AppIcon.icon/Assets").standardizedFileURL
let catalog = here.appendingPathComponent("document-icons.xcassets")
let sRGB = CGColorSpace(name: CGColorSpace.sRGB)!

// The page that macOS cuts out of the canvas, as fractions of the canvas,
// measured on macOS 27. The four right-hand columns of the app icon's 5 x 5
// grid fill its width, and the staircase ends just below the folded corner.
let pageLeft = 0.18
let pageBottom = 0.926
let tile = 0.16
let columns = 4
let rows = 5

let paper: RGB = (241, 240, 239)

// The small sizes use flat tiles, without the pale ones at the edges, the
// texture and the glow: the colors of the app icon's simplified version.
let flatTiles: [[RGB?]] = [
    [nil, nil, nil, nil],
    [nil, nil, (239, 163, 144), nil],
    [nil, (243, 154, 106), (242, 122, 78), (234, 90, 66)],
    [(241, 176, 155), (249, 183, 98), (246, 154, 86), (236, 90, 62)],
    [(239, 116, 80), (246, 140, 82), (241, 117, 73), (227, 67, 45)]
]
let flatGray: RGB = (201, 199, 197)

func color(_ c: RGB) -> CGColor {
    CGColor(srgbRed: Double(c.0) / 255, green: Double(c.1) / 255, blue: Double(c.2) / 255, alpha: 1)
}

/// A bitmap whose origin is at the top left.
func draw(_ size: Int, _ body: (CGContext) -> Void) -> CGImage {
    let context = CGContext(data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: 0,
        space: sRGB, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    context.interpolationQuality = .high
    context.translateBy(x: 0, y: Double(size))
    context.scaleBy(x: 1, y: -1)
    body(context)
    return context.makeImage()!
}

/// Draws an image upright into a context whose origin is at the top left.
func place(_ image: CGImage, in rect: CGRect, of context: CGContext) {
    context.saveGState()
    context.translateBy(x: rect.minX, y: rect.maxY)
    context.scaleBy(x: 1, y: -1)
    context.draw(image, in: CGRect(origin: .zero, size: rect.size))
    context.restoreGState()
}

func layer(_ name: String) -> CGImage {
    guard let image = NSImage(contentsOf: layers.appendingPathComponent("\(name).svg")) else {
        fatalError("cannot read \(name).svg in \(layers.path)")
    }
    return draw(1024) { context in
        var rect = CGRect(x: 0, y: 0, width: 1024, height: 1024)
        place(image.cgImage(forProposedRect: &rect, context: nil, hints: nil)!, in: rect, of: context)
    }
}

let background = layer("background")
let tiles = layer("tiles")
let glow = layer("glow")

/// The tiles without their color, lighter, as pieces that have not arrived.
let grayTiles: CGImage = {
    let input = CIImage(cgImage: tiles)
    let output = input
        .applyingFilter("CIColorControls", parameters: [kCIInputSaturationKey: 0, kCIInputContrastKey: 0.35])
        .applyingFilter("CIColorMatrix", parameters: [
            "inputBiasVector": CIVector(x: 0.195, y: 0.19, z: 0.185, w: 0)
        ])
    return CIContext().createCGImage(output, from: input.extent, format: .RGBA8, colorSpace: sRGB)!
}()

/// The app icon's artwork with its layers blended as in icon.json.
func artwork(incomplete: Bool) -> CGImage {
    draw(1024) { context in
        let full = CGRect(x: 0, y: 0, width: 1024, height: 1024)
        let bottomRow = CGRect(x: 0, y: 1024.0 * 4 / 5, width: 1024, height: 1024.0 / 5)
        place(background, in: full, of: context)
        if incomplete {
            context.saveGState()
            context.clip(to: CGRect(x: 0, y: 0, width: 1024, height: bottomRow.minY))
            place(grayTiles, in: full, of: context)
            context.restoreGState()
            context.clip(to: bottomRow)
        }
        place(tiles, in: full, of: context)
        context.setBlendMode(.screen)
        place(glow, in: full, of: context)
    }
}

func detailedFill(_ size: Int, _ artwork: CGImage) -> CGImage {
    draw(size) { context in
        let canvas = Double(size)
        context.setFillColor(color(paper))
        context.fill(CGRect(x: 0, y: 0, width: canvas, height: canvas))
        // The artwork's first column falls outside the page.
        let side = tile * Double(rows) * canvas
        place(artwork, in: CGRect(x: (pageLeft - tile) * canvas, y: pageBottom * canvas - side, width: side, height: side),
            of: context)
        // Bleed past the page's right and bottom edges.
        let edge = side / Double(rows) / 40
        let right = (pageLeft - tile) * canvas + side
        let bottom = pageBottom * canvas
        if let strip = context.makeImage() {
            let column = strip.cropping(to: CGRect(x: Int(right - edge) - 1, y: 0, width: 1, height: size))!
            place(column, in: CGRect(x: right - 1, y: 0, width: canvas - right + 1, height: canvas), of: context)
        }
        if let strip = context.makeImage() {
            let row = strip.cropping(to: CGRect(x: 0, y: Int(bottom - edge) - 1, width: size, height: 1))!
            place(row, in: CGRect(x: 0, y: bottom - 1, width: canvas, height: canvas - bottom + 1), of: context)
        }
    }
}

/// Flat tiles on whole pixels, one pixel apart from 32 px up.
func flatFill(_ size: Int, incomplete: Bool) -> CGImage {
    draw(size) { context in
        let canvas = Double(size)
        context.setFillColor(color(paper))
        context.fill(CGRect(x: 0, y: 0, width: canvas, height: canvas))
        let gap = size < 32 ? 0.0 : (canvas / 40).rounded()
        for (y, row) in flatTiles.enumerated() {
            for (x, tileColor) in row.enumerated() {
                guard let tileColor else { continue }
                let left = ((pageLeft + Double(x) * tile) * canvas).rounded()
                var right = ((pageLeft + Double(x + 1) * tile) * canvas).rounded() - gap
                let top = ((pageBottom - Double(rows - y) * tile) * canvas).rounded() + gap
                var bottom = ((pageBottom - Double(rows - y - 1) * tile) * canvas).rounded()
                if x == columns - 1 { right = canvas }
                if y == rows - 1 { bottom = canvas }
                context.setFillColor(color(incomplete && y < rows - 1 ? flatGray : tileColor))
                context.fill(CGRect(x: left, y: top, width: right - left, height: bottom - top))
            }
        }
    }
}

func write(_ image: CGImage, to url: URL) throws {
    let data = NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])!
    try data.write(to: url)
}

for (name, incomplete) in [("torrent-document", false), ("incomplete-data", true)] {
    let set = catalog.appendingPathComponent("\(name).iconset")
    try FileManager.default.createDirectory(at: set, withIntermediateDirectories: true)
    let art = artwork(incomplete: incomplete)
    for points in [16, 32, 128, 256, 512] {
        for scale in [1, 2] {
            let size = points * scale
            let image = size <= 64 ? flatFill(size, incomplete: incomplete) : detailedFill(size, art)
            let suffix = scale == 2 ? "@2x" : ""
            try write(image, to: set.appendingPathComponent("icon_\(points)x\(points)\(suffix).png"))
        }
    }
}
try Data("{\n  \"info\" : {\n    \"author\" : \"xcode\",\n    \"version\" : 1\n  }\n}\n".utf8)
    .write(to: catalog.appendingPathComponent("Contents.json"))
