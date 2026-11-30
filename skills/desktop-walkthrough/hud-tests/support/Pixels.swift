// What the two checks of the acting UI share: reading the pixels of a view drawn off screen and of
// a captured window, both as sRGB bytes, so a test names colours the way the code under test does.
import AppKit

/// The pixels of a picture as sRGB bytes, rows from the top.
///
/// Why it exists: a capture comes back in the display's colour space (Display P3 on a built-in
/// display) and a view drawn off screen in whatever its context has; converting both to sRGB here
/// lets one reader serve the render tests (V) and the captures (R). Made by
/// {@link PixelGrid.drawing} and {@link PixelGrid.picture}.
struct PixelGrid {
    let width: Int
    let height: Int
    /// Premultiplied RGBA, four bytes per pixel, the top row first.
    private let bytes: [UInt8]

    /// The picture of an image, converted to sRGB.
    ///
    /// @param image - Any image; a capture carries its display's colour space.
    /// @returns Nil when a bitmap of that size cannot be made.
    init?(image: CGImage) {
        let width = image.width, height = image.height
        guard width > 0, height > 0, let space = CGColorSpace(name: CGColorSpace.sRGB) else { return nil }
        var bytes = [UInt8](repeating: 0, count: width * height * 4)
        let drawn: Bool = bytes.withUnsafeMutableBytes { raw in
            guard let context = CGContext(data: raw.baseAddress, width: width, height: height, bitsPerComponent: 8,
                                          bytesPerRow: width * 4, space: space,
                                          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
            context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
            return true
        }
        guard drawn else { return nil }
        self.width = width
        self.height = height
        self.bytes = bytes
    }

    /// Draw a view off screen and read what it drew: no window, no screen, no permission.
    ///
    /// @param view - The view, with the frame it should be drawn at.
    /// @param scale - Pixels per point of the drawing.
    /// @returns The view's pixels, or nil when the bitmap cannot be made.
    static func drawing(of view: NSView, scale: Int) -> PixelGrid? {
        let width = Int(view.bounds.width.rounded(.up)) * scale, height = Int(view.bounds.height.rounded(.up)) * scale
        guard width > 0, height > 0, let space = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                                      space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        context.scaleBy(x: CGFloat(scale), y: CGFloat(scale))
        view.displayIgnoringOpacity(view.bounds, in: NSGraphicsContext(cgContext: context, flipped: false))
        return context.makeImage().flatMap { PixelGrid(image: $0) }
    }

    /// Read a picture file, such as a window captured with `screencapture`.
    ///
    /// @param path - Path of a PNG.
    /// @returns Its pixels, or nil when the file is missing or is no picture.
    static func picture(at path: String) -> PixelGrid? {
        guard let source = CGImageSourceCreateWithURL(URL(fileURLWithPath: path) as CFURL, nil),
              let image = CGImageSourceCreateImageAtIndex(source, 0, nil) else { return nil }
        return PixelGrid(image: image)
    }

    /// One pixel as stored: colour multiplied by opacity, then the opacity.
    ///
    /// @param x - Column from the left.
    /// @param y - Row from the top.
    /// @returns The four bytes, or all zero outside the picture.
    func pixel(_ x: Int, _ y: Int) -> (red: UInt8, green: UInt8, blue: UInt8, alpha: UInt8) {
        guard x >= 0, y >= 0, x < width, y < height else { return (0, 0, 0, 0) }
        let offset = (y * width + x) * 4
        return (bytes[offset], bytes[offset + 1], bytes[offset + 2], bytes[offset + 3])
    }

    /// One pixel's own colour, with its opacity divided out (a translucent glow keeps its hue).
    ///
    /// @param x - Column from the left.
    /// @param y - Row from the top.
    /// @returns The colour and the opacity; black for a clear pixel.
    func colour(_ x: Int, _ y: Int) -> (red: Int, green: Int, blue: Int, alpha: Int) {
        let stored = pixel(x, y)
        guard stored.alpha > 0 else { return (0, 0, 0, 0) }
        func straight(_ channel: UInt8) -> Int { min(255, Int((Double(channel) * 255 / Double(stored.alpha)).rounded())) }
        return (straight(stored.red), straight(stored.green), straight(stored.blue), Int(stored.alpha))
    }

    /// The largest colour channel of any pixel in a range of columns, over every row.
    ///
    /// @param columns - The columns to look at.
    /// @returns 0 to 255: how bright the brightest thing in that strip is.
    func brightness(columns: Range<Int>) -> Int {
        var brightest = 0
        for y in 0..<height {
            for x in columns {
                let stored = pixel(x, y)
                brightest = max(brightest, Int(max(stored.red, max(stored.green, stored.blue))))
            }
        }
        return brightest
    }

    /// The first and the last column that hold something brighter than a level, over every row.
    ///
    /// @param level - A channel value above which a pixel counts as ink.
    /// @returns The two columns, or nil when nothing is that bright.
    func inkedColumns(above level: Int) -> (first: Int, last: Int)? {
        var first: Int?, last: Int?
        for x in 0..<width where brightness(columns: x..<(x + 1)) > level {
            if first == nil { first = x }
            last = x
        }
        guard let first, let last else { return nil }
        return (first, last)
    }
}

extension PixelGrid: Equatable {
    static func == (left: PixelGrid, right: PixelGrid) -> Bool {
        left.width == right.width && left.height == right.height && left.bytes == right.bytes
    }
}
