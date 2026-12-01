import SwiftUI
import CoreImage
import CoreImage.CIFilterBuiltins

/// DIFF-19 — the QR code printed on a book's cover and day pages, pointing at the DIFF-18 link.
///
/// Generated with CoreImage's `CIQRCodeGenerator` (no dependency) and kept as a **module matrix**,
/// not a bitmap: the page draws one filled square per dark module, so in the PDF the code is vector
/// and stays razor-sharp at any print resolution, and in a page image it is rasterised once at
/// 300 dpi with no resampling blur.
///
/// The link carries no access of its own. A private journey's QR is the same URL a published one
/// would have, and it opens only for someone who already has the journey — its owner, or a family
/// member it was shared with through iCloud. Printing it publishes nothing.
struct BookQRCode: Equatable, Sendable {

    /// The encoded text, exactly.
    let payload: String
    /// `size × size` modules, row-major from the top-left, `true` = dark. Excludes the quiet zone.
    let modules: [Bool]
    let size: Int

    /// Printed edge of the code, quiet zone excluded. ~20 mm: comfortably scannable by a phone held
    /// over a book at reading distance, and small enough to stay out of the way.
    static let printedEdgeMM: CGFloat = 20
    static var printedEdge: CGFloat { printedEdgeMM * BookFormat.pointsPerMM }

    /// The white border every QR reader needs, in modules (the spec's minimum is 4).
    static let quietZoneModules = 4

    /// Error correction "Q" (25 %): a printed page gets scuffed, folded and photographed at an angle,
    /// and the link is short enough that the extra modules cost nothing in size.
    init?(payload: String) {
        let filter = CIFilter.qrCodeGenerator()
        filter.message = Data(payload.utf8)
        filter.correctionLevel = "Q"
        guard let output = filter.outputImage else { return nil }

        // CoreImage pads the code with a one-module margin; render at one pixel per module and strip it.
        let context = CIContext(options: [.useSoftwareRenderer: true])
        let extent = output.extent.integral
        guard let cg = context.createCGImage(output, from: extent) else { return nil }
        let width = cg.width, height = cg.height
        guard width == height, width > 2 else { return nil }

        var gray = [UInt8](repeating: 255, count: width * height)
        guard let bitmap = CGContext(data: &gray, width: width, height: height, bitsPerComponent: 8,
                                     bytesPerRow: width, space: CGColorSpaceCreateDeviceGray(),
                                     bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return nil }
        bitmap.draw(cg, in: CGRect(x: 0, y: 0, width: width, height: height))

        // Trim the white border CoreImage added, whatever its width.
        let dark = { (x: Int, y: Int) -> Bool in gray[y * width + x] < 128 }
        let rows = (0 ..< height).filter { y in (0 ..< width).contains { dark($0, y) } }
        let cols = (0 ..< width).filter { x in (0 ..< height).contains { dark(x, $0) } }
        guard let top = rows.first, let bottom = rows.last,
              let left = cols.first, let right = cols.last,
              bottom - top == right - left else { return nil }

        let n = bottom - top + 1
        var modules = [Bool](repeating: false, count: n * n)
        for y in 0 ..< n {
            for x in 0 ..< n { modules[y * n + x] = dark(left + x, top + y) }
        }
        self.payload = payload
        self.modules = modules
        self.size = n
    }

    func isDark(x: Int, y: Int) -> Bool { modules[y * size + x] }

    /// A bitmap of the code with its quiet zone, `pixelsPerModule` pixels per module — for tests and
    /// for anything that needs a raster. The page itself draws `BookQRCodeView` instead.
    func image(pixelsPerModule: Int = 8) -> CGImage? {
        let total = (size + 2 * Self.quietZoneModules) * pixelsPerModule
        guard let context = CGContext(data: nil, width: total, height: total, bitsPerComponent: 8,
                                      bytesPerRow: 0, space: CGColorSpaceCreateDeviceGray(),
                                      bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return nil }
        context.setFillColor(gray: 1, alpha: 1)
        context.fill(CGRect(x: 0, y: 0, width: total, height: total))
        context.setFillColor(gray: 0, alpha: 1)
        for y in 0 ..< size {
            for x in 0 ..< size where isDark(x: x, y: y) {
                // CoreGraphics' origin is bottom-left; module rows run from the top.
                let px = (x + Self.quietZoneModules) * pixelsPerModule
                let py = total - (y + Self.quietZoneModules + 1) * pixelsPerModule
                context.fill(CGRect(x: px, y: py, width: pixelsPerModule, height: pixelsPerModule))
            }
        }
        return context.makeImage()
    }
}

/// Draws a `BookQRCode` as vector squares. The quiet zone is the view's own white padding, so the
/// code can be placed against anything and still scan.
struct BookQRCodeView: View {
    let code: BookQRCode
    var ink: Color = .black

    var body: some View {
        let quiet = CGFloat(BookQRCode.quietZoneModules)
        Canvas { context, canvasSize in
            let module = canvasSize.width / (CGFloat(code.size) + 2 * quiet)
            var path = Path()
            for y in 0 ..< code.size {
                for x in 0 ..< code.size where code.isDark(x: x, y: y) {
                    // A hair of overlap so adjacent modules never show an anti-aliased seam.
                    path.addRect(CGRect(x: (CGFloat(x) + quiet) * module,
                                        y: (CGFloat(y) + quiet) * module,
                                        width: module + 0.01, height: module + 0.01))
                }
            }
            context.fill(path, with: .color(ink))
        }
        .background(Color.white)
        .aspectRatio(1, contentMode: .fit)
        .accessibilityHidden(true)
    }

    /// The edge of the whole view, quiet zone included, for a code that prints `printedEdge` wide.
    static func outerEdge(for code: BookQRCode) -> CGFloat {
        let quiet = CGFloat(BookQRCode.quietZoneModules)
        return BookQRCode.printedEdge * (CGFloat(code.size) + 2 * quiet) / CGFloat(code.size)
    }
}
