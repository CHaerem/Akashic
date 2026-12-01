import Foundation
import SwiftUI
import UIKit
import ImageIO
import UniformTypeIdentifiers

/// DIFF-19 — one image per page, at print size, and the export that bundles them with the PDF.
///
/// ## Why page images at all
/// Consumer photo-book services (the ones a family actually orders from) build a book in their own
/// editor, and the editor's unit is a page-sized image: drop one onto each page in a full-bleed
/// layout and the book is done. Their PDF routes, where they exist, want a PDF built from their own
/// InDesign template, which no app can produce generically. So the vendor-neutral outputs are both:
/// a PDF to read, print at home or hand to a print shop, and one sRGB JPEG per page at trim + bleed
/// and 300 dpi for an editor. Nothing here talks to any service — the family uploads the files.
enum BookImageEncoding {

    /// JPEG-encode `image` in sRGB, optionally tagged with a DPI so an editor that reads it places
    /// the page at its physical size.
    static func jpegData(_ image: CGImage, quality: CGFloat, dpi: CGFloat?) -> Data? {
        guard let srgbImage = srgb(image) else { return nil }
        let data = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(data, UTType.jpeg.identifier as CFString,
                                                                 1, nil) else { return nil }
        var properties: [CFString: Any] = [kCGImageDestinationLossyCompressionQuality: quality]
        if let dpi {
            properties[kCGImagePropertyDPIWidth] = dpi
            properties[kCGImagePropertyDPIHeight] = dpi
            properties[kCGImagePropertyJFIFDictionary] = [
                kCGImagePropertyJFIFXDensity: Int(dpi),
                kCGImagePropertyJFIFYDensity: Int(dpi),
                kCGImagePropertyJFIFDensityUnit: 1,   // dots per inch
            ] as [CFString: Any]
        }
        CGImageDestinationAddImage(destination, srgbImage, properties as CFDictionary)
        guard CGImageDestinationFinalize(destination) else { return nil }
        return data as Data
    }

    /// `image` converted to 8-bit sRGB if it is anything else. The conversion is a redraw, which is
    /// what CoreGraphics does with a colour-managed source drawn into an sRGB context.
    static func srgb(_ image: CGImage) -> CGImage? {
        guard let srgb = CGColorSpace(name: CGColorSpace.sRGB) else { return nil }
        if image.colorSpace?.name == CGColorSpace.sRGB, image.bitsPerComponent == 8 { return image }
        guard let context = CGContext(data: nil, width: image.width, height: image.height,
                                      bitsPerComponent: 8, bytesPerRow: 0, space: srgb,
                                      bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return nil }
        context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        return context.makeImage()
    }
}

@MainActor
enum BookPageImages {

    /// One page as an sRGB bitmap of exactly `format.pixelSize` — trim plus bleed at 300 dpi.
    ///
    /// Drawn into a bitmap context created at the exact pixel size and scaled from points, rather than
    /// through `ImageRenderer.scale`, whose output size is the page in points times the scale rounded
    /// however it rounds — and a print service computes the physical size from the pixel count.
    static func render(_ page: StoryPage, index: Int, count: Int,
                       resolved: StoryPDFRenderer.Resolved, format: BookFormat) -> CGImage? {
        let pixels = format.pixelSize
        guard let srgb = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(data: nil, width: Int(pixels.width), height: Int(pixels.height),
                                      bitsPerComponent: 8, bytesPerRow: 0, space: srgb,
                                      bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return nil }
        context.setFillColor(CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 1))
        context.fill(CGRect(origin: .zero, size: pixels))
        context.interpolationQuality = .high
        context.scaleBy(x: pixels.width / format.pageSize.width, y: pixels.height / format.pageSize.height)
        StoryPDFRenderer.drawPage(page, index: index, count: count, resolved: resolved, format: format,
                                  into: context)
        return context.makeImage()
    }

    /// File name for page `index` (0-based): zero-padded so every file browser and every upload
    /// dialog sorts them in book order, and the cover named as one.
    static func fileName(index: Int, page: StoryPage) -> String {
        let number = String(format: "%03d", index + 1)
        if case .cover = page { return "\(number)-cover.jpg" }
        return "\(number).jpg"
    }

    /// Write every page as a JPEG into `directory`, one page decoded at a time. Returns the files in
    /// page order.
    static func write(pages: [StoryPage], resolved: StoryPDFRenderer.Resolved, format: BookFormat,
                      photos: StoryPDFRenderer.PhotoSource?, to directory: URL,
                      progress: (Int) -> Void = { _ in }) throws -> [URL] {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        var files: [URL] = []
        for (index, page) in pages.enumerated() {
            try autoreleasepool {
                let pageResolved = StoryPDFRenderer.pageResolved(resolved, for: page, format: format,
                                                             photos: photos)
                guard let image = render(page, index: index, count: pages.count,
                                         resolved: pageResolved, format: format),
                      let data = BookImageEncoding.jpegData(image, quality: 0.92,
                                                            dpi: BookFormat.printDPI) else {
                    throw BookExportError.pageFailed(index + 1)
                }
                let url = directory.appendingPathComponent(fileName(index: index, page: page))
                try data.write(to: url, options: .atomic)
                files.append(url)
            }
            progress(index + 1)
        }
        return files
    }
}

enum BookExportError: LocalizedError {
    case empty
    case pageFailed(Int)
    case pdfFailed

    var errorDescription: String? {
        switch self {
        case .empty:
            return String(localized: "This journey has no days to put in a book yet.",
                          comment: "Photo book export error: the journey has nothing to paginate.")
        case let .pageFailed(page):
            return String(localized: "Page \(page) of the book could not be drawn.",
                          comment: "Photo book export error: one page failed to render. The argument is the page number.")
        case .pdfFailed:
            return String(localized: "The PDF could not be written.",
                          comment: "Photo book export error: writing the PDF file failed.")
        }
    }
}

/// The finished book on disk.
struct BookExport {
    /// `<Journey>.pdf`.
    let pdfURL: URL
    /// A `.zip` of the page JPEGs, ready for a photo-book service's editor.
    let pagesArchiveURL: URL
    let pageCount: Int
    let format: BookFormat
}

@MainActor
enum BookExporter {

    /// Make the PDF and the page images for a journey.
    ///
    /// Maps are resolved first (asynchronous); then both outputs are drawn page by page, each page's
    /// photographs decoded only while it is drawn. `progress` runs 0…1 over the whole job.
    static func export(journey: Journey,
                       photosByDay: [Int: [Photo]],
                       heroPhoto: Photo?,
                       options: BookOptions,
                       unassigned: [Photo] = [],
                       into workspace: URL,
                       progress: @escaping (Double) -> Void = { _ in }) async throws -> BookExport {
        let pages = StoryPagination.pages(journey: journey, photosByDay: photosByDay,
                                          heroPhotoID: heroPhoto?.id, options: options, unassigned: unassigned)
        // A cover, a map and a colophon around no days is not a book.
        guard pages.contains(where: { if case .dayOpening = $0 { return true } else { return false } }) else {
            throw BookExportError.empty
        }
        progress(0.02)

        let resolved = await StoryPDFRenderer.resolveMaps(pages: pages, journey: journey,
                                                          format: options.format)
        progress(0.1)
        let photos = StoryPDFRenderer.PhotoSource(
            photos: photosByDay.values.flatMap { $0 } + unassigned + [heroPhoto].compactMap { $0 })

        let base = safeFileName(journey.name)
        let pdfURL = workspace.appendingPathComponent("\(base).pdf")
        guard StoryPDFRenderer.writePDF(pages: pages, resolved: resolved, format: options.format,
                                        photos: photos, to: pdfURL) else {
            throw BookExportError.pdfFailed
        }
        progress(0.4)
        // Yield between the two halves so the progress bar actually draws.
        await Task.yield()

        let pagesFolder = workspace.appendingPathComponent("\(base) – pages", isDirectory: true)
        let total = Double(pages.count)
        _ = try BookPageImages.write(pages: pages, resolved: resolved, format: options.format,
                                     photos: photos, to: pagesFolder) { done in
            progress(0.4 + 0.55 * Double(done) / total)
        }
        let zipped = try ExportArchive.zip(folder: pagesFolder)
        // The zip is what gets shared; the loose copies would only double the space in Caches.
        try? FileManager.default.removeItem(at: pagesFolder)
        progress(1)
        return BookExport(pdfURL: pdfURL, pagesArchiveURL: zipped, pageCount: pages.count,
                          format: options.format)
    }

    /// A journey name usable as a file name everywhere a family might save it.
    static func safeFileName(_ name: String) -> String {
        let cleaned = name.components(separatedBy: CharacterSet(charactersIn: "/\\:?%*|\"<>"))
            .joined(separator: "-")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return cleaned.isEmpty ? "Akashic" : cleaned
    }
}

extension ElevationProfileModel {
    /// Whether a profile is worth printing: a route with no elevation data produces a flat line at
    /// zero, which on paper reads as a mountain trek that never left sea level.
    var hasRelief: Bool { points.count >= 2 && maxEle - minEle >= 1 && maxEle > 0 }
}
