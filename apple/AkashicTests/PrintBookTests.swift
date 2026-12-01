import XCTest
import PDFKit
import CoreImage
@testable import Akashic

/// DIFF-19 — the print-ready book: formats, links, page images.
///
/// Pagination and geometry are pure and tested without a renderer; the outputs are then produced for
/// real and measured — a PDF opened by PDFKit, page images decoded back and their pixels counted, a
/// QR code read back by CoreImage's own detector — because a print service will measure all three.
final class BookFormatTests: XCTestCase {

    /// Pinned in millimetres at 300 dpi: a print service computes the physical size from exactly these
    /// numbers, so a silent change here is a book printed at the wrong size.
    func testPixelSizeIsTrimPlusBleedAt300DPI() {
        let cases: [(BookFormat, CGSize)] = [
            (BookFormat(trim: .a4Portrait, bleed: false), CGSize(width: 2480, height: 3508)),
            (BookFormat(trim: .a4Portrait, bleed: true), CGSize(width: 2551, height: 3579)),
            (BookFormat(trim: .square300, bleed: false), CGSize(width: 3543, height: 3543)),
            (BookFormat(trim: .square300, bleed: true), CGSize(width: 3614, height: 3614)),
            (BookFormat(trim: .a4Landscape, bleed: false), CGSize(width: 3508, height: 2480)),
            (BookFormat(trim: .a4Landscape, bleed: true), CGSize(width: 3579, height: 2551)),
        ]
        for (format, expected) in cases {
            XCTAssertEqual(format.pixelSize, expected, "\(format)")
        }
    }

    func testBleedAddsThreeMillimetresOnEverySide() {
        let without = BookFormat(trim: .square300, bleed: false)
        let with = BookFormat(trim: .square300, bleed: true)
        let threeMM = 3 * 72 / 25.4
        XCTAssertEqual(with.pageSize.width - without.pageSize.width, 2 * threeMM, accuracy: 0.001)
        XCTAssertEqual(with.trimRect.minX, threeMM, accuracy: 0.001)
        XCTAssertEqual(with.trimRect.size.width, without.pageSize.width, accuracy: 0.001)
        XCTAssertEqual(without.trimRect, CGRect(origin: .zero, size: without.pageSize))
    }

    /// The A4 book keeps DIFF-07's page and margin exactly, so a book made before and after this change
    /// look the same.
    func testTheA4BookIsTheDIFF07Book() {
        XCTAssertEqual(BookFormat.a4.pageSize.width, 595, accuracy: 1)
        XCTAssertEqual(BookFormat.a4.pageSize.height, 842, accuracy: 1)
        XCTAssertEqual(BookFormat.a4.margin, 48)
    }

    func testTextStaysInsideTheTrim() {
        for trim in BookFormat.Trim.allCases {
            for bleed in [false, true] {
                let format = BookFormat(trim: trim, bleed: bleed)
                XCTAssertTrue(format.trimRect.contains(format.contentRect), "\(format)")
                XCTAssertGreaterThan(format.contentRect.minX - format.trimRect.minX, 40, "\(format)")
            }
        }
    }

    /// A photograph is decoded for the page's 300 dpi need, never the DIFF-07 1400 pt cap.
    func testPhotographsAreDecodedForPrint() {
        let square = BookFormat(trim: .square300, bleed: true)
        XCTAssertEqual(square.imagePixelEdge(fractionOfPage: 1), 3614)
        XCTAssertGreaterThan(square.imagePixelEdge(fractionOfPage: 0.5), 1400)
    }
}

final class BookQRCodeTests: XCTestCase {

    private func decode(_ image: CGImage) -> [String] {
        let detector = CIDetector(ofType: CIDetectorTypeQRCode, context: nil,
                                  options: [CIDetectorAccuracy: CIDetectorAccuracyHigh])
        return (detector?.features(in: CIImage(cgImage: image)) ?? [])
            .compactMap { ($0 as? CIQRCodeFeature)?.messageString }
    }

    /// The point of the code: a phone reading it gets exactly the DIFF-18 link, byte for byte.
    func testTheCodeDecodesBackToTheExactDayLink() throws {
        let url = try XCTUnwrap(AppInfo.journeyURL(slug: "mount-kenya", day: 3))
        let code = try XCTUnwrap(BookQRCode(payload: url.absoluteString))
        let image = try XCTUnwrap(code.image())
        XCTAssertEqual(decode(image), ["https://akashic.no/?journey=mount-kenya&day=3"])
    }

    func testTheModuleMatrixIsAQRCodeShape() throws {
        let code = try XCTUnwrap(BookQRCode(payload: "https://akashic.no/?journey=mount-kenya"))
        // Versions run 21, 25, 29 … modules; a strip of CoreImage's padding left in would break this.
        XCTAssertEqual((code.size - 21) % 4, 0, "size \(code.size)")
        // The three finder patterns: dark corners.
        XCTAssertTrue(code.isDark(x: 0, y: 0))
        XCTAssertTrue(code.isDark(x: code.size - 1, y: 0))
        XCTAssertTrue(code.isDark(x: 0, y: code.size - 1))
    }

    /// About 20 mm printed — large enough to scan from paper.
    func testThePrintedCodeIsAboutTwentyMillimetres() {
        XCTAssertEqual(BookQRCode.printedEdge / BookFormat.pointsPerMM, 20, accuracy: 0.01)
    }
}

final class PrintBookPaginationTests: XCTestCase {

    private func journey(days: Int) -> Journey {
        var route: [RouteCoordinate] = []
        for i in 0 ... days * 10 { route.append([37.3 + Double(i) * 0.002, -0.15, 3000 + Double(i * 17 % 400)]) }
        let camps = (1 ... days).map { day in
            Camp(id: "W\(day)", name: "Camp \(day)", dayNumber: day, elevation: 3000 + day * 100,
                 coordinates: [37.3 + Double(day * 10) * 0.002, -0.15], notes: "Day \(day) notes",
                 highlights: [], routePointIndex: day * 10)
        }
        return Journey(id: "J", slug: "mount-kenya", name: "Mount Kenya", country: "Kenya",
                       description: "", heroImageURL: nil, dateStarted: "2024-10-10",
                       dateEnded: "2024-10-17", isPublic: false, summitElevation: 4985,
                       totalDistance: 40, totalDays: days, centerCoordinates: nil,
                       preferredBearing: nil, preferredPitch: nil,
                       stats: TrekStats(duration: days, totalDistance: 40, totalElevationGain: 2000,
                                        totalElevationLoss: nil, highestPoint: nil),
                       route: Route(type: "LineString", coordinates: route), camps: camps)
    }

    private func photos(_ count: Int, day: Int) -> [Photo] {
        (0 ..< count).map {
            Photo(id: "d\(day)p\($0)", journeyId: "J", waypointId: nil, url: "", thumbnailURL: nil,
                  caption: nil, coordinates: nil, takenAt: nil, isHero: false, sortOrder: day * 100 + $0)
        }
    }

    private func options(_ trim: BookFormat.Trim, links: Bool = false, cap: Int? = nil) -> BookOptions {
        var options = BookOptions()
        options.format = BookFormat(trim: trim, bleed: true)
        options.includeLinks = links
        options.maxPhotosPerDay = cap
        return options
    }

    /// DIFF-22: every format tells the same story — the trim changes the layout, not the pages.
    func testEveryFormatPaginatesTheSameStory() {
        let byDay = [1: photos(10, day: 1)]
        let counts = BookFormat.Trim.allCases.map { trim in
            StoryPagination.pages(journey: journey(days: 1), photosByDay: byDay,
                                  heroPhotoID: nil, options: options(trim)).count
        }
        XCTAssertEqual(Set(counts).count, 1, "\(counts)")
    }

    func testEveryPhotographAppearsExactlyOnce() {
        let byDay = [1: photos(9, day: 1), 2: photos(3, day: 2)]
        let pages = StoryPagination.pages(journey: journey(days: 2), photosByDay: byDay,
                                          heroPhotoID: nil, options: options(.square300))
        let drawn = pages.flatMap(StoryPagination.photoIDs(on:))
        XCTAssertEqual(drawn.count, 12)
        XCTAssertEqual(Set(drawn).count, 12)
    }

    func testTheCapKeepsTheFirstPhotographsInSortOrder() {
        let pages = StoryPagination.pages(journey: journey(days: 1), photosByDay: [1: photos(10, day: 1).reversed()],
                                          heroPhotoID: nil, options: options(.square300, cap: 3))
        XCTAssertEqual(Set(pages.flatMap(StoryPagination.photoIDs(on:))), ["d1p0", "d1p1", "d1p2"])
    }

    /// With links on: the cover carries the journey's link and every day page its own day's.
    func testLinksPointAtTheJourneyAndEachDay() {
        let pages = StoryPagination.pages(journey: journey(days: 3), photosByDay: [:],
                                          heroPhotoID: nil, options: options(.square300, links: true))
        guard case let .cover(cover) = pages.first else { return XCTFail("cover first") }
        XCTAssertEqual(cover.link?.absoluteString, "https://akashic.no/?journey=mount-kenya")
        // Since DIFF-22 a day's code sits on its chapter opening.
        let dayLinks = pages.compactMap { page -> String? in
            if case let .chapterOpening(chapter) = page { return chapter.link?.absoluteString } else { return nil }
        }
        XCTAssertEqual(dayLinks, (1 ... 3).map { "https://akashic.no/?journey=mount-kenya&day=\($0)" })
    }

    /// With links off there is no link anywhere — the renderer has nothing to draw a code from.
    func testLinksOffLeavesNoLinkOnAnyPage() {
        let pages = StoryPagination.pages(journey: journey(days: 3), photosByDay: [:],
                                          heroPhotoID: nil, options: options(.square300, links: false))
        for page in pages {
            switch page {
            case let .cover(cover):    XCTAssertNil(cover.link)
            case let .dayOpening(day): XCTAssertNil(day.link)
            case let .chapterOpening(chapter): XCTAssertNil(chapter.link)
            default: break
            }
        }
    }

    /// Each day page carries the stretch of route walked that day, so its map and profile need no app.
    func testEachDayCarriesItsOwnRouteSegment() {
        let pages = StoryPagination.pages(journey: journey(days: 3), photosByDay: [:],
                                          heroPhotoID: nil, options: options(.a4Portrait))
        let segments = pages.compactMap { page -> [RouteCoordinate]? in
            if case let .dayOpening(day) = page { return day.routeSegment } else { return nil }
        }
        XCTAssertEqual(segments.count, 3)
        XCTAssertEqual(segments[0].count, 11)            // route vertices 0…10
        XCTAssertEqual(segments[1].first, segments[0].last, "day 2 starts where day 1 ended")
        XCTAssertTrue(segments.allSatisfy { $0.allSatisfy { $0.count == 3 } }, "elevation is kept")
    }

    func testVideosAreLeftOut() {
        var day = photos(3, day: 1)
        day[1].mediaType = "video"
        let pages = StoryPagination.pages(journey: journey(days: 1), photosByDay: [1: day],
                                          heroPhotoID: nil, options: options(.square300))
        XCTAssertFalse(pages.flatMap(StoryPagination.photoIDs(on:)).contains("d1p1"))
    }
}

/// The outputs, produced for real.
@MainActor
final class PrintBookRenderingTests: XCTestCase {

    private func fixtureJourney() throws -> Journey {
        try FixtureLoader.load(named: "mountKenya", bundle: Bundle(for: type(of: self)))
    }

    private func pages(links: Bool, format: BookFormat) throws -> [StoryPage] {
        var options = BookOptions()
        options.format = format
        options.includeLinks = links
        options.includeMap = true
        return StoryPagination.pages(journey: try fixtureJourney(), photosByDay: [:],
                                     heroPhotoID: nil, options: options)
    }

    private func pdfText(_ data: Data) throws -> String {
        let document = try XCTUnwrap(PDFDocument(data: data))
        return (0 ..< document.pageCount).compactMap { document.page(at: $0)?.string }.joined(separator: "\n")
    }

    func testThePDFHasTheFormatsPageSizeAndTrimBox() throws {
        let format = BookFormat(trim: .square300, bleed: true)
        let pages = try pages(links: false, format: format)
        let data = try XCTUnwrap(StoryPDFRenderer.draw(pages: pages, resolved: .init(), format: format))
        let document = try XCTUnwrap(PDFDocument(data: data))
        XCTAssertEqual(document.pageCount, pages.count)
        let page = try XCTUnwrap(document.page(at: 1))
        XCTAssertEqual(page.bounds(for: .mediaBox).width, format.pageSize.width, accuracy: 0.5)
        XCTAssertEqual(page.bounds(for: .trimBox).width, format.trimSize.width, accuracy: 0.5)
        XCTAssertEqual(page.bounds(for: .trimBox).minX, format.bleedInset, accuracy: 0.5)
    }

    /// The localised QR caption is printed with links on, and absent — with every other trace of the
    /// link — with links off.
    func testLinksOffLeavesNoTraceInThePDF() throws {
        let format = BookFormat(trim: .square300, bleed: false)
        let on = try pdfText(XCTUnwrap(StoryPDFRenderer.draw(pages: pages(links: true, format: format),
                                                             resolved: .init(), format: format)))
        let off = try pdfText(XCTUnwrap(StoryPDFRenderer.draw(pages: pages(links: false, format: format),
                                                              resolved: .init(), format: format)))
        XCTAssertTrue(on.contains("Akashic"), "links on prints the caption; got \(on.prefix(300))")
        XCTAssertTrue(on.contains("Scan to open day 2"), "each day's caption names its day")
        XCTAssertFalse(off.contains("Scan to open"), "links off must leave no caption")
        XCTAssertFalse(off.contains("akashic.no"))
    }

    /// The fixture's own notes reach the square book's pages as text.
    func testTheDayNotesReachTheSquareBook() throws {
        let format = BookFormat(trim: .square300, bleed: true)
        let journey = try fixtureJourney()
        let text = try pdfText(XCTUnwrap(StoryPDFRenderer.draw(pages: pages(links: false, format: format),
                                                               resolved: .init(), format: format)))
        let firstNotes = try XCTUnwrap(journey.camps.first?.notes)
        XCTAssertTrue(text.contains(String(firstNotes.prefix(24))), "got \(text.prefix(400))")
    }

    /// One image per page, at exactly trim + bleed at 300 dpi, in book order.
    func testPageImagesMatchThePageCountAndPrintSize() throws {
        let format = BookFormat(trim: .square300, bleed: true)
        let pages = try pages(links: true, format: format)
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("book-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: directory) }

        let files = try BookPageImages.write(pages: pages, resolved: .init(), format: format,
                                             photos: nil, to: directory)
        XCTAssertEqual(files.count, pages.count)
        XCTAssertEqual(files.first?.lastPathComponent, "001-cover.jpg")
        XCTAssertEqual(files.map(\.lastPathComponent), files.map(\.lastPathComponent).sorted())

        for url in [files[0], files[2]] {
            let source = try XCTUnwrap(CGImageSourceCreateWithURL(url as CFURL, nil))
            let props = try XCTUnwrap(CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any])
            XCTAssertEqual(props[kCGImagePropertyPixelWidth] as? Int, 3614)
            XCTAssertEqual(props[kCGImagePropertyPixelHeight] as? Int, 3614)
            XCTAssertEqual((props[kCGImagePropertyDPIWidth] as? NSNumber)?.intValue, 300)
            let image = try XCTUnwrap(CGImageSourceCreateImageAtIndex(source, 0, nil))
            XCTAssertEqual(image.colorSpace?.name, CGColorSpace.sRGB)
        }
    }

    /// The code printed on a day page, read back off the rendered page image — the same thing a phone
    /// does with the printed book.
    func testTheDayPagesCodeScansOffTheRenderedPage() throws {
        let format = BookFormat(trim: .square300, bleed: true)
        let pages = try pages(links: true, format: format)
        let index = try XCTUnwrap(pages.firstIndex { if case .chapterOpening = $0 { return true } else { return false } })
        guard case let .chapterOpening(chapter) = pages[index], let dayNumber = chapter.dayNumbers.first else { return XCTFail() }
        let image = try XCTUnwrap(BookPageImages.render(pages[index], index: index, count: pages.count,
                                                        resolved: .init(), format: format))
        let detector = CIDetector(ofType: CIDetectorTypeQRCode, context: nil,
                                  options: [CIDetectorAccuracy: CIDetectorAccuracyHigh])
        let found = (detector?.features(in: CIImage(cgImage: image)) ?? [])
            .compactMap { ($0 as? CIQRCodeFeature)?.messageString }
        XCTAssertEqual(found, ["https://akashic.no/?journey=mount-kenya&day=\(dayNumber)"])
    }
}

/// Writes sample pages of the demo Mount Kenya journey as a square book with links on, for a person
/// to look at. Skipped unless `AKASHIC_BOOK_SAMPLES_DIR` is set (pass it to `xcodebuild` as
/// `TEST_RUNNER_AKASHIC_BOOK_SAMPLES_DIR=<dir>`); the language is the test run's, so run it once
/// plain and once with `-testLanguage nb`. Uses only the bundled demo art and generated placeholder
/// images — never a real photograph. Spreads are written as one image of two facing pages.
@MainActor
final class PrintBookSampleTests: XCTestCase {

    func testWriteSamplePages() async throws {
        guard let dir = ProcessInfo.processInfo.environment["AKASHIC_BOOK_SAMPLES_DIR"], !dir.isEmpty else {
            throw XCTSkip("set AKASHIC_BOOK_SAMPLES_DIR to write sample pages")
        }
        let out = URL(fileURLWithPath: dir, isDirectory: true)
        try FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
        let norwegian = Locale.preferredLanguages.first?.hasPrefix("nb") == true
            || Bundle.main.preferredLocalizations.first == "nb"
        let prefix = norwegian ? "nb" : "en"

        let journey = try FixtureLoader.load(named: "mountKenya", bundle: Bundle(for: type(of: self)))
        let (photosByDay, hero) = try SampleImages.photos(for: journey, norwegian: norwegian)
        var options = BookOptions(format: BookFormat(trim: .square300, bleed: true))
        options.includeLinks = true
        options.people = norwegian ? "Anna, Per, Kari og Ola" : "Anna, Per, Kari and Ola"
        options.dedication = norwegian ? "Til mamma – som alltid ville høre om turen."
                                       : "For Mum — who always wanted to hear about the trip."

        // Two placeholder photographs no camp claims, as a family's travel days produce: the book
        // gives the arrival day a chapter of its own and puts the journey home last.
        var travel: [Photo] = []
        for (id, taken) in [("sample-arrival", "2024-10-10T10:00:00Z"), ("sample-home", "2024-10-17T16:00:00Z")] {
            var p = try XCTUnwrap(photosByDay.values.flatMap { $0 }.first)
            p.id = id
            p.takenAt = taken
            p.caption = nil
            p.localOriginalPath = Bundle.main.url(forResource: "demo-kilimanjaro-summit", withExtension: "jpg")?.path
            travel.append(p)
        }
        let pages = StoryPagination.pages(journey: journey, photosByDay: photosByDay,
                                          heroPhotoID: hero.id, options: options, unassigned: travel)
        let resolved = await StoryPDFRenderer.resolveMaps(pages: pages, journey: journey, format: options.format)
        let source = StoryPDFRenderer.PhotoSource(photos: photosByDay.values.flatMap { $0 } + travel + [hero])

        func render(_ index: Int) throws -> CGImage {
            let pageResolved = StoryPDFRenderer.pageResolved(resolved, for: pages[index], format: options.format,
                                                             photos: source)
            return try XCTUnwrap(BookPageImages.render(pages[index], index: index, count: pages.count,
                                                       resolved: pageResolved, format: options.format))
        }
        func first(_ match: (StoryPage) -> Bool) -> Int? { pages.firstIndex(where: match) }

        // The kinds a reviewer needs to see: single pages, and the two spreads as facing pairs.
        var singles: [(Int, String)] = [(0, "cover")]
        var spreads: [(Int, String)] = []
        if let i = first({ $0 == .map }) { spreads.append((i, "opening-spread")) }
        if let i = first({ if case let .chapterOpening(c) = $0 { return c.dayNumbers == [3] } else { return false } }) {
            singles.append((i, "chapter-opening"))
            singles.append((i + 1, "the-day"))
        }
        if let i = first({ if case let .chapterOpening(c) = $0 { return c.dayNumbers.isEmpty } else { return false } }) {
            singles.append((i, "travel-day"))
        }
        if let i = first({ if case let .dayOpening(d) = $0 { return d.name.hasPrefix("Safari") } else { return false } }) {
            singles.append((i - 1, "safari-chapter"))
            singles.append((i, "safari-day"))
        }
        if let i = first({ if case .highlightPhoto = $0 { return true } else { return false } }) {
            spreads.append((i, "highlight-spread"))
        }
        if let i = first({ if case let .photos(_, ids) = $0 { return ids.count == 3 } else { return false } }) {
            singles.append((i, "photo-page"))
        }
        singles.append((pages.count - 1, "closing"))

        var written = 0
        for (index, name) in singles {
            let png = try XCTUnwrap(SampleImages.png([try render(index)], maxEdge: 1200))
            try png.write(to: out.appendingPathComponent("\(prefix)-\(String(format: "%02d", index + 1))-\(name).png"))
            written += 1
        }
        for (index, name) in spreads where index + 1 < pages.count {
            let png = try XCTUnwrap(SampleImages.png([try render(index), try render(index + 1)], maxEdge: 1800))
            try png.write(to: out.appendingPathComponent("\(prefix)-\(String(format: "%02d", index + 1))-\(name).png"))
            written += 1
        }
        print("wrote \(written) \(prefix) samples of a \(pages.count)-page book to \(out.path)")
    }
}

/// Placeholder images for the sample book: the repo's three generated demo artworks plus simple
/// painted landscapes, written to a temporary directory. Nothing here is a photograph of anyone.
@MainActor
enum SampleImages {

    static func photos(for journey: Journey, norwegian: Bool = false) throws -> ([Int: [Photo]], Photo) {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("book-samples-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)

        var files: [URL] = []
        for name in ["demo-mount-kenya", "demo-kilimanjaro-summit", "demo-inca-trail"] {
            if let url = Bundle.main.url(forResource: name, withExtension: "jpg") { files.append(url) }
        }
        for seed in 0 ..< 10 {
            let url = dir.appendingPathComponent("painted-\(seed).jpg")
            try painted(seed: seed).write(to: url)
            files.append(url)
        }

        var order = 0
        func photo(_ url: URL, day: Int) -> Photo {
            order += 1
            var p = Photo(id: "sample-\(order)", journeyId: journey.id, waypointId: nil, url: "",
                          thumbnailURL: nil, caption: nil, coordinates: nil, takenAt: nil,
                          isHero: false, sortOrder: order)
            p.localOriginalPath = url.path
            if order % 4 == 2 {
                p.caption = norwegian ? "Plassholderbilde – her kommer et ekte bilde fra turen."
                                      : "Placeholder image — a real photograph from the trip goes here."
            }
            return p
        }
        var byDay: [Int: [Photo]] = [:]
        var cursor = 0
        // Two to five photographs a day, cycling the images, so the book has a photo page or two.
        for (i, day) in Set(journey.camps.map(\.dayNumber)).sorted().enumerated() {
            let count = [4, 3, 6, 9, 4][i % 5]
            byDay[day] = (0 ..< count).map { _ in
                defer { cursor += 1 }
                return photo(files[cursor % files.count], day: day)
            }
        }
        let hero = photo(files[0], day: 1)
        return (byDay, hero)
    }

    /// A simple painted landscape — sky gradient, three ridge lines — at 3000 × 2000.
    static func painted(seed: Int) throws -> Data {
        let size = CGSize(width: 3000, height: 2000)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let palettes: [[UIColor]] = [
            [UIColor(red: 0.98, green: 0.80, blue: 0.55, alpha: 1), UIColor(red: 0.55, green: 0.62, blue: 0.80, alpha: 1)],
            [UIColor(red: 0.62, green: 0.80, blue: 0.95, alpha: 1), UIColor(red: 0.90, green: 0.94, blue: 0.98, alpha: 1)],
            [UIColor(red: 0.95, green: 0.65, blue: 0.50, alpha: 1), UIColor(red: 0.45, green: 0.40, blue: 0.60, alpha: 1)],
        ]
        let sky = palettes[seed % palettes.count]
        let image = UIGraphicsImageRenderer(size: size, format: format).image { ctx in
            let cg = ctx.cgContext
            let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(),
                                      colors: [sky[1].cgColor, sky[0].cgColor] as CFArray, locations: [0, 1])!
            cg.drawLinearGradient(gradient, start: .zero, end: CGPoint(x: 0, y: size.height), options: [])
            var rng = SeededRandom(seed: UInt64(seed + 1))
            for layer in 0 ..< 3 {
                let base = size.height * (0.45 + CGFloat(layer) * 0.15)
                let path = UIBezierPath()
                path.move(to: CGPoint(x: 0, y: size.height))
                var x: CGFloat = 0
                while x <= size.width {
                    path.addLine(to: CGPoint(x: x, y: base - CGFloat(rng.next() % 300) * (1 - CGFloat(layer) * 0.25)))
                    x += 150
                }
                path.addLine(to: CGPoint(x: size.width, y: size.height))
                path.close()
                let shade = 0.18 + CGFloat(2 - layer) * 0.14
                UIColor(red: shade * 0.8, green: shade, blue: shade * 0.9, alpha: 1).setFill()
                path.fill()
            }
        }
        return try XCTUnwrap(image.jpegData(compressionQuality: 0.9))
    }

    /// The pages side by side (one page, or a spread of two), scaled to fit `maxEdge`.
    static func png(_ images: [CGImage], maxEdge: CGFloat) -> Data? {
        guard let firstImage = images.first else { return nil }
        let full = CGSize(width: CGFloat(images.reduce(0) { $0 + $1.width }), height: CGFloat(firstImage.height))
        let scale = min(1, maxEdge / max(full.width, full.height))
        let size = CGSize(width: (full.width * scale).rounded(), height: (full.height * scale).rounded())
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.preferredRange = .standard
        return UIGraphicsImageRenderer(size: size, format: format).pngData { _ in
            var x: CGFloat = 0
            for image in images {
                let w = CGFloat(image.width) * scale
                UIImage(cgImage: image).draw(in: CGRect(x: x, y: 0, width: w, height: size.height))
                x += w
            }
        }
    }
}

/// A tiny deterministic generator, so the painted placeholders are the same on every run.
struct SeededRandom {
    private var state: UInt64
    init(seed: UInt64) { state = seed &* 0x9E3779B97F4A7C15 }
    mutating func next() -> UInt64 {
        state ^= state << 13; state ^= state >> 7; state ^= state << 17
        return state
    }
}

/// The export the sheet runs, end to end: a PDF whose page count matches pagination, and a zip of
/// page images next to it.
@MainActor
final class BookExporterTests: XCTestCase {

    func testTheExportWritesAPDFAndAPageArchive() async throws {
        let journey = try FixtureLoader.load(named: "mountKenya", bundle: Bundle(for: type(of: self)))
        let (photosByDay, hero) = try SampleImages.photos(for: journey)
        var options = BookOptions()
        options.format = BookFormat(trim: .a4Portrait, bleed: false)
        options.includeLinks = true
        let workspace = FileManager.default.temporaryDirectory
            .appendingPathComponent("book-export-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: workspace, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: workspace) }

        var progress: [Double] = []
        let export = try await BookExporter.export(journey: journey, photosByDay: photosByDay,
                                                   heroPhoto: hero, options: options,
                                                   into: workspace) { progress.append($0) }

        let expected = StoryPagination.pages(journey: journey, photosByDay: photosByDay,
                                             heroPhotoID: hero.id, options: options).count
        XCTAssertEqual(export.pageCount, expected)
        let document = try XCTUnwrap(PDFDocument(url: export.pdfURL))
        XCTAssertEqual(document.pageCount, expected)
        let zipSize = try XCTUnwrap(FileManager.default.attributesOfItem(atPath: export.pagesArchiveURL.path)[.size] as? Int)
        XCTAssertGreaterThan(zipSize, 100_000, "a zip of page images, not an empty archive")
        XCTAssertEqual(progress.last, 1)
        XCTAssertEqual(progress, progress.sorted(), "progress only moves forward")
        // Photographs are embedded compressed: a 300 dpi A4 book of ~20 pages must not be hundreds of
        // megabytes of raw bitmaps.
        let pdfSize = try XCTUnwrap(FileManager.default.attributesOfItem(atPath: export.pdfURL.path)[.size] as? Int)
        XCTAssertLessThan(pdfSize, 60_000_000, "PDF is \(pdfSize) bytes")
    }

    func testAJourneyWithNoDaysIsRefusedWithAReason() async throws {
        var journey = try FixtureLoader.load(named: "mountKenya", bundle: Bundle(for: type(of: self)))
        journey.camps = []
        do {
            _ = try await BookExporter.export(journey: journey, photosByDay: [:], heroPhoto: nil,
                                              options: BookOptions(),
                                              into: FileManager.default.temporaryDirectory)
            XCTFail("an empty journey must not produce a book")
        } catch let error as BookExportError {
            XCTAssertNotNil(error.errorDescription)
        }
    }
}

/// DIFF-22 — the book tells a story. Run on the demo Mount Kenya journey, whose shape is the real
/// case: five trek days, two camps on the summit day, and a safari lodge far off the route.
@MainActor
final class BookStoryTests: XCTestCase {

    private func kenya() throws -> Journey {
        try FixtureLoader.load(named: "mountKenya", bundle: Bundle(for: type(of: self)))
    }

    private func photos(_ journey: Journey, perDay: Int = 5) -> [Int: [Photo]] {
        var order = 0
        var byDay: [Int: [Photo]] = [:]
        for day in Set(journey.camps.map(\.dayNumber)).sorted() {
            byDay[day] = (0 ..< perDay).map { i in
                order += 1
                return Photo(id: "d\(day)-\(i)", journeyId: journey.id, waypointId: nil, url: "", thumbnailURL: nil,
                             caption: nil, coordinates: nil, takenAt: nil, isHero: false, sortOrder: order)
            }
        }
        return byDay
    }

    private func pages(_ journey: Journey, _ byDay: [Int: [Photo]], _ options: BookOptions = BookOptions()) -> [StoryPage] {
        StoryPagination.pages(journey: journey, photosByDay: byDay, heroPhotoID: nil, options: options)
    }

    private func chapters(_ pages: [StoryPage]) -> [StoryChapter] {
        pages.compactMap { if case let .chapterOpening(c) = $0 { return c } else { return nil } }
    }

    // MARK: Shape

    /// Cover, then the opening spread — the whole route on a left page facing the headline numbers.
    func testTheBookOpensWithCoverThenTheOpeningSpread() throws {
        let journey = try kenya()
        let pages = pages(journey, photos(journey))
        guard case .cover = pages[0], case .map = pages[1], case let .overview(overview) = pages[2] else {
            return XCTFail("cover, map, overview; got \(pages.prefix(3))")
        }
        XCTAssertEqual(overview.headline.count, 3, "distance, highest point, days")
        XCTAssertFalse(overview.text.isEmpty, "the journey's own description")
        guard case .colophon = pages.last else { return XCTFail("the book closes on the colophon") }
    }

    /// One chapter per day by default; the summit day's two camps stay in one chapter.
    func testOneChapterPerDay() throws {
        let journey = try kenya()
        XCTAssertEqual(chapters(pages(journey, photos(journey))).map(\.dayNumbers), [[1], [2], [3], [4], [5]])
    }

    func testMergedDaysShareAChapter() throws {
        let journey = try kenya()
        var options = BookOptions()
        options.mergedDays = [2, 3]
        XCTAssertEqual(chapters(pages(journey, photos(journey), options)).map(\.dayNumbers), [[1, 2, 3], [4], [5]])
    }

    /// The safari lodge lies far off the trek's route: always its own chapter, never merged.
    func testADayOffTheRouteIsAlwaysItsOwnChapter() throws {
        let journey = try kenya()
        var options = BookOptions()
        options.mergedDays = [5]
        XCTAssertEqual(chapters(pages(journey, photos(journey), options)).last?.dayNumbers, [5])
    }

    /// A chapter opens with one large photograph, the place and one sentence.
    func testAChapterOpensWithAPhotographThePlaceAndOneSentence() throws {
        let journey = try kenya()
        let chapter = try XCTUnwrap(chapters(pages(journey, photos(journey))).first)
        XCTAssertEqual(chapter.heroPhotoID, "d1-0", "the first — best curated — photograph by default")
        XCTAssertEqual(chapter.title, "Mt. Kenya Bandas")
        XCTAssertEqual(chapter.sentence, "Drive from Nairobi, lunch in Chogoria, then 4x4 to forest edge.")
        XCTAssertFalse(chapter.figures.isEmpty)
    }

    func testAPickedChapterHeroIsUsedAndAStalePickFallsBack() throws {
        let journey = try kenya()
        var options = BookOptions()
        options.chapterHeroes = [1: "d1-3", 2: "photo-that-was-deleted"]
        let opened = chapters(pages(journey, photos(journey), options))
        XCTAssertEqual(opened[0].heroPhotoID, "d1-3")
        XCTAssertEqual(opened[1].heroPhotoID, "d2-0")
    }

    // MARK: The highlight spread

    /// Exactly one highlight spread, on the summit day by default, with its photograph on a left page
    /// facing the profile — a spread, not two pages that merely follow each other.
    func testExactlyOneHighlightSpreadFacingItsProfile() throws {
        let journey = try kenya()
        let pages = pages(journey, photos(journey))
        let indices = pages.indices.filter { if case .highlightPhoto = pages[$0] { return true } else { return false } }
        XCTAssertEqual(indices.count, 1)
        let i = try XCTUnwrap(indices.first)
        XCTAssertEqual((i + 1) % 2, 0, "the photograph is on an even, left-hand page (page \(i + 1))")
        guard case let .highlightProfile(highlight) = pages[i + 1] else { return XCTFail("the profile faces it") }
        XCTAssertEqual(highlight.dayNumber, 4, "the summit day")
        XCTAssertNotNil(highlight.km)
    }

    func testAPickedHighlightDayMovesTheSpread() throws {
        let journey = try kenya()
        var options = BookOptions()
        options.highlightDay = 2
        let highlight = pages(journey, photos(journey), options).compactMap { page -> StoryHighlight? in
            if case let .highlightProfile(h) = page { return h } else { return nil }
        }
        XCTAssertEqual(highlight.map(\.dayNumber), [2])
    }

    // MARK: Rhythm, photographs, regeneration

    /// No two neighbouring photo pages hold the same number of photographs within a chapter's run —
    /// the book never settles into a uniform grid.
    func testPhotoPagesDoNotRepeatTheirLayoutBackToBack() throws {
        let journey = try kenya()
        let pages = pages(journey, photos(journey, perDay: 14))
        var previous: Int?
        var repeats = 0
        for page in pages {
            if case let .photos(_, ids) = page {
                if ids.count == previous { repeats += 1 }
                previous = ids.count
            } else {
                previous = nil
            }
        }
        XCTAssertLessThanOrEqual(repeats, 1, "only a chapter's remainder may repeat its neighbour")
    }

    /// Every photograph appears exactly once — hero, highlight, photo pages and closing partition them.
    func testEveryPhotographAppearsOnce() throws {
        let journey = try kenya()
        let byDay = photos(journey, perDay: 7)
        let drawn = pages(journey, byDay).flatMap(StoryPagination.photoIDs(on:))
        XCTAssertEqual(drawn.count, Set(drawn).count, "none twice")
        XCTAssertEqual(Set(drawn), Set(byDay.values.flatMap { $0 }.map(\.id)), "none lost")
    }

    /// The family adds photographs later: the choices still hold and the new ones join their days.
    func testAddingPhotographsLaterKeepsTheChoices() throws {
        let journey = try kenya()
        var options = BookOptions()
        options.chapterHeroes = [3: "d3-2"]
        options.dedication = "For Mum"
        var byDay = photos(journey)
        byDay[3]?.append(Photo(id: "from-an-old-phone", journeyId: journey.id, waypointId: nil, url: "",
                               thumbnailURL: nil, caption: nil, coordinates: nil, takenAt: nil,
                               isHero: false, sortOrder: 999))
        let pages = pages(journey, byDay, options)
        XCTAssertEqual(chapters(pages).first { $0.dayNumbers == [3] }?.heroPhotoID, "d3-2")
        XCTAssertTrue(pages.flatMap(StoryPagination.photoIDs(on:)).contains("from-an-old-phone"))
        guard case let .colophon(colophon) = pages.last else { return XCTFail() }
        XCTAssertEqual(colophon.dedication, "For Mum")
    }

    func testTheClosingPageCarriesAPhotoThePeopleAndTheDedication() throws {
        let journey = try kenya()
        var options = BookOptions()
        options.people = "  Anna, Per  "
        options.dedication = "For Mum"
        guard case let .colophon(colophon) = pages(journey, photos(journey), options).last else { return XCTFail() }
        XCTAssertNotNil(colophon.photoID)
        XCTAssertEqual(colophon.people, "Anna, Per")
        XCTAssertEqual(colophon.dedication, "For Mum")
    }

    // MARK: Labels

    /// The fixture labels day 1 "Day 2" (it counts trip days; the trek began on the second). Printed
    /// under the badge "1" that contradicts it, so the book prints the real date instead: 11 Oct 2024.
    func testNoLabelContradictsTheDayBadge() throws {
        let journey = try kenya()
        let formatter = StoryFormatting()
        let first = try XCTUnwrap(journey.camps.first)
        XCTAssertEqual(first.dateLabel, "Day 2", "the fixture's own label, as imported")
        let printed = try XCTUnwrap(formatter.dateLabel([first], journey: journey))
        // "Friday" is fine; "Day 2" is not.
        XCTAssertNil(StoryFormatting.tripDays(printed), "got \(printed)")
        XCTAssertFalse(printed.contains("Day 2"), "got \(printed)")
        XCTAssertTrue(printed.contains("11") && printed.contains("2024"), "the real date; got \(printed)")
        for page in pages(journey, photos(journey)) {
            if case let .dayOpening(day) = page {
                XCTAssertNil(day.dateLabel.flatMap(StoryFormatting.tripDays), "\(day.name): \(day.dateLabel ?? "")")
            }
        }
    }

    func testTripDayLabelsAreRead() {
        XCTAssertEqual(StoryFormatting.tripDays("Day 2").map { [$0.0, $0.1] }, [2, 2])
        XCTAssertEqual(StoryFormatting.tripDays("Day 6-7").map { [$0.0, $0.1] }, [6, 7])
        XCTAssertEqual(StoryFormatting.tripDays("Day 5 (PM)").map { [$0.0, $0.1] }, [5, 5])
        XCTAssertEqual(StoryFormatting.tripDays("Dag 3").map { [$0.0, $0.1] }, [3, 3])
        XCTAssertNil(StoryFormatting.tripDays("Summit morning"))
    }

    // MARK: The whole journey (coordinator review, 2026-12-01)

    private func dated(_ id: String, _ takenAt: String?) -> Photo {
        Photo(id: id, journeyId: "J", waypointId: nil, url: "", thumbnailURL: nil, caption: nil,
              coordinates: nil, takenAt: takenAt, isHero: false, sortOrder: 500)
    }

    /// The demo journey stores 4 days (its trek) but runs 10–17 October with a safari after it. The
    /// book prints the dates right under the count, so the count comes from the dates: 8.
    func testTheDayCountComesFromTheDates() throws {
        let journey = try kenya()
        XCTAssertEqual(journey.totalDays, 4, "the stored count, as the fixture has it")
        let pages = pages(journey, photos(journey))
        guard case let .overview(overview) = pages[2], case let .colophon(colophon) = pages.last else { return XCTFail() }
        let days = String(localized: "Days")
        XCTAssertEqual(overview.headline.first { $0.label == days }?.value, "8")
        XCTAssertEqual(colophon.totals.first { $0.label == days }?.value, "8")
    }

    /// Photographs no camp claims are part of the journey: a travel-day photograph gets a chapter of
    /// its own at its place in time; one inside a chapter's dates joins that chapter. Before, the
    /// book dropped them silently.
    func testPhotographsWithoutACampAreToldInTheirPlaceInTime() throws {
        let journey = try kenya()
        var byDay = photos(journey)
        byDay[7] = [dated("matcher-day-7", nil)]                      // trip day 7 = 16 Oct, inside the safari
        let unassigned = [dated("arrival", "2024-10-10T09:30:00Z"),   // before the trek starts (11 Oct)
                          dated("safari", "2024-10-16T07:00:00Z"),    // the safari chapter covers 15–16 Oct
                          dated("flight-home", "2024-10-17T18:00:00Z")]
        let pages = StoryPagination.pages(journey: journey, photosByDay: byDay, heroPhotoID: nil,
                                          options: BookOptions(), unassigned: unassigned)
        let opened = chapters(pages)
        XCTAssertEqual(opened.first?.dayNumbers, [], "the arrival day opens the story")
        XCTAssertEqual(opened.first?.heroPhotoID, "arrival")
        XCTAssertTrue(opened.first?.title.contains("2024") ?? false, "a dated title: \(opened.first?.title ?? "")")
        XCTAssertEqual(opened.last?.heroPhotoID, "flight-home", "the journey home closes it")
        XCTAssertEqual(opened.map { $0.dayNumbers }, [[], [1], [2], [3], [4], [5], []])
        let drawn = Set(pages.flatMap(StoryPagination.photoIDs(on:)))
        XCTAssertTrue(drawn.isSuperset(of: ["arrival", "safari", "flight-home", "matcher-day-7"]), "none dropped")
    }

    /// The demo's day 3 leg is 4 route points and 2.4 km against a recorded 7 km. Printed, that is
    /// three straight strokes and a profile contradicting the number beside it, so the leg is left
    /// out and the day shows where it was instead. A well-drawn leg is untouched.
    func testACoarseLegIsNotPrinted() throws {
        let journey = try kenya()
        let legs = Dictionary(uniqueKeysWithValues: pages(journey, photos(journey)).compactMap { page -> (String, Int)? in
            if case let .dayOpening(day) = page { return (day.name, day.routeSegment.count) } else { return nil }
        })
        XCTAssertEqual(legs["Lake Michaelson Camp"], 0, "coarse: hidden")
        XCTAssertGreaterThanOrEqual(legs["Sirimon Gate (Finish)"] ?? 0, StoryPagination.minimumLegPoints, "detailed: kept")
        XCTAssertEqual(legs["Safari: Saruni Basecamp"], 0, "off the route: no leg at all")
    }

    // MARK: Saved choices

    func testOptionsRoundTripAndAnOlderSavedBlobStillOpens() throws {
        var options = BookOptions(format: BookFormat(trim: .square300, bleed: true))
        options.mergedDays = [2]
        options.chapterHeroes = [1: "p"]
        options.people = "Anna"
        let data = try JSONEncoder().encode(options)
        XCTAssertEqual(try JSONDecoder().decode(BookOptions.self, from: data), options)

        let older = Data(#"{"format":{"trim":"a4Portrait","bleed":false},"includeLinks":true}"#.utf8)
        let decoded = try JSONDecoder().decode(BookOptions.self, from: older)
        XCTAssertTrue(decoded.includeLinks)
        XCTAssertEqual(decoded.dedication, "")
    }
}
