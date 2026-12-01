import Foundation
import SwiftUI
import MapKit
import UIKit
import ImageIO
import os
import UniformTypeIdentifiers

/// DIFF-07 — draws a paginated `StoryBook` to a PDF. DIFF-19 — and to print-ready page images.
///
/// Everything structural is explained on `StoryBook`; this file is the pixels half. Two constraints
/// drive its whole shape:
///   * **`ImageRenderer` is synchronous and gets no run loop**, so every photograph must already be a
///     decoded `UIImage` before a page is drawn. Hence the page views take `UIImage` rather than a URL.
///   * **A SwiftUI `Map` renders blank** in that renderer, so maps are `MKMapSnapshotter` images —
///     asynchronous, and therefore resolved up front, before any page is drawn.
///
/// ## Page by page (DIFF-19)
/// DIFF-07 decoded every referenced photograph up front at 1400 pt. At 300 dpi a full-page photograph
/// of a 30 cm book is ~3600 px on its long side — about 50 MB decoded — so a book of sixty is several
/// gigabytes held at once and the phone would kill the app. So photographs are now loaded *per page*
/// from a `PhotoSource`, drawn, and released before the next page; only the maps (small, and
/// asynchronous) are resolved ahead. Each loaded photograph is re-encoded as JPEG and drawn from that,
/// which lets the PDF embed it compressed instead of as a raw bitmap.
@MainActor
struct StoryPDFRenderer {

    /// A4 at 72 dpi — the DIFF-07 page, kept for callers that have no format.
    static var pageSize: CGSize { BookFormat.a4.pageSize }
    static var margin: CGFloat { BookFormat.a4.margin }

    /// Everything the pages need that is resolved before drawing starts.
    struct Resolved {
        /// Photographs already decoded. A `PhotoSource` adds each page's own to a copy of this while
        /// that page is drawn, so in a real export this holds nothing; tests fill it directly.
        var images: [String: UIImage] = [:]
        var routeSnapshot: UIImage?
        /// DIFF-19: each day's map, keyed by `StoryDay.campID`.
        var daySnapshots: [String: UIImage] = [:]
        /// DIFF-19: the whole journey's elevation profile, printed under the route map.
        var routeProfile: ElevationProfileModel?
        /// DIFF-19: where each day ends along that profile, in km — only camps that lie on the route
        /// (a safari lodge two hundred kilometres away has no place on a mountain's profile).
        var routeDayMarks: [(dayNumber: Int, km: Double)] = []
        /// DIFF-22: photo captions, printed under a photograph shown alone on its page.
        var captions: [String: String] = [:]
    }

    /// Loads one page's photographs on demand, at the size the format needs, from the files on disk.
    struct PhotoSource {
        let urls: [String: URL]
        let captions: [String: String]

        init(photos: [Photo]) {
            var urls: [String: URL] = [:]
            var captions: [String: String] = [:]
            for photo in photos {
                // Prefer the original: a 400 px thumbnail is visibly soft at any print size.
                if let url = photo.originalFileURL ?? photo.thumbnailFileURL { urls[photo.id] = url }
                if let caption = photo.caption?.trimmingCharacters(in: .whitespacesAndNewlines), !caption.isEmpty {
                    captions[photo.id] = caption
                }
            }
            self.urls = urls
            self.captions = captions
        }

        /// Photographs for `page`, decoded at no more than the format's 300 dpi need.
        func images(for page: StoryPage, format: BookFormat) -> [String: UIImage] {
            let ids = StoryPagination.photoIDs(on: page)
            guard !ids.isEmpty else { return [:] }
            let edge = format.imagePixelEdge(fractionOfPage: StoryPageView.slotFraction(for: page, format: format))
            var images: [String: UIImage] = [:]
            for id in ids {
                guard let url = urls[id],
                      let image = StoryPDFRenderer.printImage(at: url, maxPixelEdge: edge) else { continue }
                images[id] = image
            }
            return images
        }
    }

    // MARK: - Public entry

    /// Render a journey to PDF data — the DIFF-07 A4 entry point. Holds the whole PDF in memory, so
    /// it suits a screen-sized book; `writeBook` streams to disk for print.
    static func render(journey: Journey,
                       photosByDay: [Int: [Photo]],
                       heroPhoto: Photo?,
                       includeMap: Bool = true) async -> Data? {
        var options = BookOptions()
        options.includeMap = includeMap
        let pages = StoryPagination.pages(journey: journey, photosByDay: photosByDay,
                                          heroPhotoID: heroPhoto?.id, options: options)
        let all = photosByDay.values.flatMap { $0 } + [heroPhoto].compactMap { $0 }
        let resolved = await resolveMaps(pages: pages, journey: journey, format: options.format)
        return draw(pages: pages, resolved: resolved, format: options.format,
                    photos: PhotoSource(photos: all))
    }

    // MARK: - Resolution (async, before any drawing)

    /// The maps and the profile. Photographs are not resolved here: see `PhotoSource`.
    static func resolveMaps(pages: [StoryPage], journey: Journey, format: BookFormat) async -> Resolved {
        var resolved = Resolved()
        resolved.routeProfile = ElevationProfileModel(journey: journey).flatMap { $0.hasRelief ? $0 : nil }
        resolved.routeDayMarks = dayMarks(journey: journey)
        let route = coordinates(journey.route.coordinates)

        if pages.contains(.map) {
            // Each day's number where it ended, so the opening map is also the book's table of days.
            var seen = Set<Int>()
            let labels = journey.camps
                .filter { BookStory.isOnRoute($0, route: journey.route.coordinates) && seen.insert($0.dayNumber).inserted }
                .map { (coordinate: $0.clCoordinate, text: "\($0.dayNumber)") }
            resolved.routeSnapshot = await mapSnapshot(highlight: route, context: [], labels: labels,
                                                       size: StoryPageView.routeMapSize(format),
                                                       lineWidth: 3)
        }
        for case let .dayOpening(day) in pages {
            let segment = coordinates(day.routeSegment)
            guard let camp = journey.camps.first(where: { $0.id == day.campID }) else { continue }
            if segment.count >= 2 {
                // Zoomed to the day's own leg, the rest of the route faint for context.
                resolved.daySnapshots[day.campID] = await mapSnapshot(highlight: segment, context: route,
                                                                      size: StoryPageView.dayMapSize(format),
                                                                      lineWidth: 2.5)
            } else {
                // No leg: the first camp is the trailhead, or the day was spent somewhere off the
                // route (a safari after the trek). Zoom in on the place itself — close for a camp on
                // the route, regional for one off it — rather than the whole mountain with a dot.
                let onRoute = BookStory.isOnRoute(camp, route: journey.route.coordinates)
                resolved.daySnapshots[day.campID] = await mapSnapshot(highlight: [], context: onRoute ? route : [],
                                                                      pin: camp.clCoordinate,
                                                                      pinSpan: onRoute ? 0.07 : 1.6,
                                                                      size: StoryPageView.dayMapSize(format),
                                                                      lineWidth: 2.5)
            }
        }
        return resolved
    }

    /// Each camp's position along the route in km, for camps within 1 km of it.
    static func dayMarks(journey: Journey) -> [(dayNumber: Int, km: Double)] {
        let route = journey.route.coordinates.filter { $0.count >= 2 }
        guard route.count >= 2 else { return [] }
        var cumulative = [0.0]
        for i in 1 ..< route.count {
            cumulative.append(cumulative[i - 1] + ExtendedStatsCalculator.distanceKm(
                lat1: route[i - 1][1], lon1: route[i - 1][0], lat2: route[i][1], lon2: route[i][0]))
        }
        return journey.camps.compactMap { camp in
            guard camp.coordinates.count >= 2 else { return nil }
            var best = (index: 0, km: Double.greatestFiniteMagnitude)
            for (i, p) in route.enumerated() {
                let d = ExtendedStatsCalculator.distanceKm(lat1: camp.coordinates[1], lon1: camp.coordinates[0],
                                                           lat2: p[1], lon2: p[0])
                if d < best.km { best = (i, d) }
            }
            return best.km <= 1 ? (camp.dayNumber, cumulative[best.index]) : nil
        }
    }

    /// Decode at a bounded size rather than loading full resolution and scaling afterwards —
    /// `kCGImageSourceThumbnailMaxPixelSize` never materialises the full bitmap.
    static func downscaledImage(at url: URL, maxEdge: CGFloat) -> UIImage? {
        downscaledCGImage(at: url, maxEdge: maxEdge).map { UIImage(cgImage: $0) }
    }

    nonisolated private static func downscaledCGImage(at url: URL, maxEdge: CGFloat) -> CGImage? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,   // honour EXIF orientation
            kCGImageSourceThumbnailMaxPixelSize: maxEdge,
        ]
        return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
    }

    /// A photograph ready to print: at most `maxPixelEdge`, converted to sRGB (an iPhone HEIC is
    /// Display P3, and print services assume sRGB unless told otherwise), and JPEG-backed so a PDF
    /// embeds it compressed. Never upscaled: a small original stays small and honest.
    nonisolated static func printImage(at url: URL, maxPixelEdge: CGFloat) -> UIImage? {
        guard let cg = downscaledCGImage(at: url, maxEdge: maxPixelEdge),
              let data = BookImageEncoding.jpegData(cg, quality: 0.9, dpi: nil) else { return nil }
        return UIImage(data: data)
    }

    // MARK: - Maps

    static func coordinates(_ route: [RouteCoordinate]) -> [CLLocationCoordinate2D] {
        route.compactMap { point in
            point.count >= 2 ? CLLocationCoordinate2D(latitude: point[1], longitude: point[0]) : nil
        }
    }

    /// A map image at print resolution. `MKMapSnapshotter` rather than a SwiftUI `Map`, which renders
    /// blank inside `ImageRenderer`; lines are drawn over the snapshot by hand because a snapshotter
    /// renders base map only. `context` (the whole route, faint) gives a day's leg its place.
    static func mapSnapshot(highlight: [CLLocationCoordinate2D],
                            context: [CLLocationCoordinate2D],
                            pin: CLLocationCoordinate2D? = nil,
                            pinSpan: CLLocationDegrees? = nil,
                            labels: [(coordinate: CLLocationCoordinate2D, text: String)] = [],
                            size: CGSize,
                            lineWidth: CGFloat) async -> UIImage? {
        let framed = highlight.count >= 2 ? highlight : context + [pin].compactMap { $0 }
        guard framed.count >= 2 || pin != nil, size.width > 0, size.height > 0 else { return nil }

        // Snapshot at 300 dpi; fall back to lower scales if a large request is refused, because a
        // slightly softer map is far better than a page that says there is none.
        for scale in [BookFormat.pixelsPerPoint, 3, 2] {
            let options = MKMapSnapshotter.Options()
            if let pin, let pinSpan, highlight.count < 2 {
                let lngSpan = pinSpan * Double(size.width / size.height) / max(cos(pin.latitude * .pi / 180), 0.01)
                options.region = MKCoordinateRegion(center: pin, span: MKCoordinateSpan(latitudeDelta: pinSpan,
                                                                                        longitudeDelta: lngSpan))
            } else {
                options.region = region(covering: framed, aspect: size.width / size.height)
            }
            options.size = size
            options.traitCollection = UITraitCollection { traits in
                traits.displayScale = scale
                traits.userInterfaceStyle = .light   // paper, not the app's dark canvas
            }
            options.preferredConfiguration = MKStandardMapConfiguration(elevationStyle: .flat,
                                                                        emphasisStyle: .muted)
            let outcome = await snapshot(options, timeout: snapshotTimeout)
            guard case let .done(snapshot) = outcome else {
                // A refused size is worth retrying smaller; a snapshotter that never answered is not,
                // and every retry would cost the family another wait.
                if case .timedOut = outcome { return nil }
                continue
            }

            let format = UIGraphicsImageRendererFormat()
            format.scale = scale
            format.preferredRange = .standard
            format.opaque = true
            let image = UIGraphicsImageRenderer(size: size, format: format).image { _ in
                snapshot.image.draw(at: .zero)
                func stroke(_ coords: [CLLocationCoordinate2D], color: UIColor, width: CGFloat) {
                    guard coords.count >= 2 else { return }
                    let path = UIBezierPath()
                    for (index, coord) in coords.enumerated() {
                        let point = snapshot.point(for: coord)
                        index == 0 ? path.move(to: point) : path.addLine(to: point)
                    }
                    color.setStroke()
                    path.lineWidth = width
                    path.lineJoinStyle = .round
                    path.lineCapStyle = .round
                    path.stroke()
                }
                stroke(context, color: UIColor(white: 0.25, alpha: 0.45), width: lineWidth * 0.6)
                stroke(highlight, color: UIColor(red: 0.29, green: 0.31, blue: 0.75, alpha: 1),
                       width: lineWidth)
                // Start and end of the leg, so the direction of the day reads on paper; or the one place
                // a day without a leg was spent.
                let ends = pin.map { [($0 as CLLocationCoordinate2D?, true)] }
                    ?? [(highlight.first, false), (highlight.last, true)]
                for (coord, filled) in ends {
                    guard let coord else { continue }
                    let p = snapshot.point(for: coord)
                    let r = lineWidth * 1.6
                    let dot = UIBezierPath(ovalIn: CGRect(x: p.x - r, y: p.y - r, width: 2 * r, height: 2 * r))
                    UIColor.white.setFill(); dot.fill()
                    UIColor(red: 0.29, green: 0.31, blue: 0.75, alpha: 1).set()
                    dot.lineWidth = lineWidth * 0.6
                    filled ? dot.fill() : dot.stroke()
                }
                // Day numbers: a white disc with the number in the accent, legible over any terrain.
                let font = UIFont.systemFont(ofSize: lineWidth * 3.2, weight: .bold)
                for label in labels {
                    let p = snapshot.point(for: label.coordinate)
                    let r = lineWidth * 3
                    let disc = UIBezierPath(ovalIn: CGRect(x: p.x - r, y: p.y - r, width: 2 * r, height: 2 * r))
                    UIColor.white.setFill(); disc.fill()
                    UIColor(red: 0.29, green: 0.31, blue: 0.75, alpha: 1).setStroke()
                    disc.lineWidth = lineWidth * 0.5; disc.stroke()
                    let text = NSAttributedString(string: label.text, attributes: [
                        .font: font, .foregroundColor: UIColor(red: 0.29, green: 0.31, blue: 0.75, alpha: 1)])
                    let ts = text.size()
                    text.draw(at: CGPoint(x: p.x - ts.width / 2, y: p.y - ts.height / 2))
                }
            }
            guard let cg = image.cgImage,
                  let data = BookImageEncoding.jpegData(cg, quality: 0.9, dpi: nil) else { return image }
            return UIImage(data: data, scale: scale)
        }
        return nil
    }

    /// How long one map may take. Measured: `MKMapSnapshotter` normally answers in well under a
    /// second, and in one simulator run it never answered at all — no error, no callback, the export
    /// suspended for good. A book with a missing map is recoverable; a sheet stuck at "Making the
    /// book…" is not.
    static let snapshotTimeout: TimeInterval = 20

    /// `@unchecked`: a `Snapshot` is an immutable result handed across exactly once, from the
    /// snapshotter's completion on the main queue to the awaiting main-actor caller.
    private enum SnapshotOutcome: @unchecked Sendable {
        case done(MKMapSnapshotter.Snapshot)
        case failed
        case timedOut
    }

    /// `MKMapSnapshotter.start`, bounded by `timeout`. The snapshotter is cancelled on timeout so it
    /// cannot answer later into a continuation that has already resumed.
    private static func snapshot(_ options: MKMapSnapshotter.Options,
                                 timeout: TimeInterval) async -> SnapshotOutcome {
        let snapshotter = MKMapSnapshotter(options: options)
        let resumed = OSAllocatedUnfairLock(initialState: false)
        return await withCheckedContinuation { (continuation: CheckedContinuation<SnapshotOutcome, Never>) in
            @Sendable func finish(_ outcome: SnapshotOutcome) {
                let first = resumed.withLock { done -> Bool in
                    defer { done = true }
                    return !done
                }
                if first { continuation.resume(returning: outcome) }
            }
            snapshotter.start(with: .main) { snapshot, _ in
                finish(snapshot.map(SnapshotOutcome.done) ?? .failed)
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + timeout) {
                snapshotter.cancel()
                finish(.timedOut)
            }
        }
    }

    /// DIFF-07's original signature, kept for its callers.
    static func routeSnapshot(journey: Journey) async -> UIImage? {
        await mapSnapshot(highlight: coordinates(journey.route.coordinates), context: [],
                          size: StoryPageView.routeMapSize(.a4), lineWidth: 3)
    }

    /// Region covering every coordinate, with a margin so the polyline never touches the edge, widened
    /// to the slot's aspect so the leg is centred rather than letterboxed against one side.
    static func region(covering coords: [CLLocationCoordinate2D], aspect: CGFloat = 1) -> MKCoordinateRegion {
        let lats = coords.map(\.latitude), lngs = coords.map(\.longitude)
        guard let minLat = lats.min(), let maxLat = lats.max(),
              let minLng = lngs.min(), let maxLng = lngs.max() else {
            return MKCoordinateRegion()
        }
        let center = CLLocationCoordinate2D(latitude: (minLat + maxLat) / 2,
                                           longitude: (minLng + maxLng) / 2)
        // A floor as well as padding: a single-day track spanning 200 m would otherwise zoom to
        // a meaningless close-up of one hillside.
        var latDelta = max((maxLat - minLat) * 1.4, 0.01)
        var lngDelta = max((maxLng - minLng) * 1.4, 0.01)
        // Longitude degrees shrink with latitude; compare spans in comparable units.
        let lngScale = max(cos(center.latitude * .pi / 180), 0.01)
        if aspect > 0 {
            if lngDelta * lngScale / latDelta < aspect {
                lngDelta = latDelta * aspect / lngScale
            } else {
                latDelta = lngDelta * lngScale / aspect
            }
        }
        return MKCoordinateRegion(center: center,
                                  span: MKCoordinateSpan(latitudeDelta: latDelta, longitudeDelta: lngDelta))
    }

    // MARK: - Drawing

    /// The SwiftUI view for one page.
    static func pageView(_ page: StoryPage, index: Int, count: Int,
                         resolved: Resolved, format: BookFormat) -> some View {
        StoryPageView(page: page, resolved: resolved, pageNumber: index + 1, pageCount: count,
                      format: format)
            .frame(width: format.pageSize.width, height: format.pageSize.height)
            .environment(\.colorScheme, .light)
    }

    /// Draw one page into `context`, whose coordinate space is the page in points with a bottom-left
    /// origin (CoreGraphics' own, which is what `ImageRenderer.render` draws into).
    static func drawPage(_ page: StoryPage, index: Int, count: Int,
                         resolved: Resolved, format: BookFormat, into context: CGContext) {
        let renderer = ImageRenderer(content: pageView(page, index: index, count: count,
                                                       resolved: resolved, format: format))
        renderer.proposedSize = ProposedViewSize(format.pageSize)
        renderer.render { _, render in render(context) }
    }

    /// `resolved` plus this page's photographs from `photos`.
    static func pageResolved(_ resolved: Resolved, for page: StoryPage, format: BookFormat,
                         photos: PhotoSource?) -> Resolved {
        guard let photos else { return resolved }
        var copy = resolved
        copy.images.merge(photos.images(for: page, format: format)) { held, _ in held }
        copy.captions.merge(photos.captions) { held, _ in held }
        return copy
    }

    /// The whole book as PDF data. Kept in memory — fine for tests and the A4 screen book.
    static func draw(pages: [StoryPage], resolved: Resolved, format: BookFormat = .a4,
                     photos: PhotoSource? = nil) -> Data? {
        guard !pages.isEmpty else { return nil }
        let data = NSMutableData()
        guard let consumer = CGDataConsumer(data: data as CFMutableData) else { return nil }
        guard writePDF(pages: pages, resolved: resolved, format: format, photos: photos,
                       consumer: consumer) else { return nil }
        return data as Data
    }

    /// The whole book as a PDF file, streamed page by page so memory holds one page at a time.
    @discardableResult
    static func writePDF(pages: [StoryPage], resolved: Resolved, format: BookFormat,
                         photos: PhotoSource?, to url: URL) -> Bool {
        guard !pages.isEmpty, let consumer = CGDataConsumer(url: url as CFURL) else { return false }
        return writePDF(pages: pages, resolved: resolved, format: format, photos: photos,
                        consumer: consumer)
    }

    /// The PDF carries a TrimBox and a BleedBox, so print software knows where the knife falls without
    /// being told separately; with bleed off all three boxes are the page.
    private static func writePDF(pages: [StoryPage], resolved: Resolved, format: BookFormat,
                                 photos: PhotoSource?, consumer: CGDataConsumer) -> Bool {
        var mediaBox = CGRect(origin: .zero, size: format.pageSize)
        guard let pdf = CGContext(consumer: consumer, mediaBox: &mediaBox, nil) else { return false }
        // TrimBox in PDF space: the same inset on every side, so flipping the y axis changes nothing.
        let trimBox = format.trimRect
        for (index, page) in pages.enumerated() {
            autoreleasepool {
                let pageInfo: [CFString: Any] = [
                    kCGPDFContextMediaBox: NSData(bytes: &mediaBox, length: MemoryLayout<CGRect>.size),
                    kCGPDFContextTrimBox: boxData(trimBox),
                    kCGPDFContextBleedBox: boxData(mediaBox),
                ]
                pdf.beginPDFPage(pageInfo as CFDictionary)
                drawPage(page, index: index, count: pages.count,
                         resolved: pageResolved(resolved, for: page, format: format, photos: photos),
                         format: format, into: pdf)
                pdf.endPDFPage()
            }
        }
        pdf.closePDF()
        return true
    }

    private static func boxData(_ rect: CGRect) -> NSData {
        var box = rect
        return NSData(bytes: &box, length: MemoryLayout<CGRect>.size)
    }
}
