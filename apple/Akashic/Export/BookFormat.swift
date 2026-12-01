import Foundation
import CoreGraphics

/// DIFF-19 — the physical shape of a printed book: trim size, bleed, and the resolution it is
/// drawn at.
///
/// ## Why the page is measured in real points
/// DIFF-07 drew one A4 page in a 595 × 842 pt space and capped photographs at 1400 pt, which is
/// about 170 dpi across a full A4 page — visibly soft in print. A print service wants 300 dpi at the
/// trim size, so every size here is derived from millimetres: one point is 1/72 inch on paper, which
/// makes a 13 pt note print at 13 pt in every format, and the pixel size of a page image is simply
/// the physical size at `printDPI`.
///
/// ## Bleed
/// A page that is cut after printing needs its background and any edge-to-edge photograph to run
/// past the cut line, or a fraction of a millimetre of misregistration leaves a white sliver. With
/// `bleed` on, the page grows by `bleedMM` on every side; `trimRect` is where the knife falls and all
/// text stays inside it by at least `margin`. With bleed off the page *is* the trim — the form a
/// person viewing the PDF on a screen wants.
///
/// No vendor appears in this file on purpose. The trims are standard sizes most consumer photo-book
/// services offer, and the outputs (a PDF, and one JPEG per page) are what any of them accept. The
/// "no print pipeline" decision stands: Akashic makes the files, the family orders the book.
struct BookFormat: Equatable, Hashable, Sendable, Codable {

    enum Trim: String, CaseIterable, Identifiable, Sendable, Codable {
        /// 210 × 297 mm. The DIFF-07 book, and what a person prints at home.
        case a4Portrait
        /// 300 × 300 mm. The large square most photo-book services offer, and the one that suits a
        /// journey: a full-width photograph and a map both sit well in a square.
        case square300
        /// 297 × 210 mm.
        case a4Landscape

        var id: String { rawValue }

        /// The name shown in the format picker.
        var label: LocalizedStringResource {
            switch self {
            case .a4Portrait:  return LocalizedStringResource("A4 portrait", comment: "Photo book format: A4, taller than wide.")
            case .square300:   return LocalizedStringResource("Square, 30 × 30 cm", comment: "Photo book format: the large square size.")
            case .a4Landscape: return LocalizedStringResource("A4 landscape", comment: "Photo book format: A4, wider than tall.")
            }
        }

        /// Width × height in millimetres.
        var millimetres: CGSize {
            switch self {
            case .a4Portrait:  return CGSize(width: 210, height: 297)
            case .square300:   return CGSize(width: 300, height: 300)
            case .a4Landscape: return CGSize(width: 297, height: 210)
            }
        }
    }

    var trim: Trim
    var bleed: Bool

    /// The DIFF-07 book: A4, no bleed.
    static let a4 = BookFormat(trim: .a4Portrait, bleed: false)

    /// Bleed on each side. 3 mm is the figure print services ask for almost universally.
    static let bleedMM: CGFloat = 3
    /// The resolution page images and photographs are prepared for.
    static let printDPI: CGFloat = 300

    static let pointsPerMM: CGFloat = 72 / 25.4

    // MARK: - Geometry (points)

    /// The finished, cut page.
    var trimSize: CGSize {
        CGSize(width: trim.millimetres.width * Self.pointsPerMM,
               height: trim.millimetres.height * Self.pointsPerMM)
    }

    /// Bleed on each side, in points; zero with bleed off.
    var bleedInset: CGFloat { bleed ? Self.bleedMM * Self.pointsPerMM : 0 }

    /// The whole drawn page: the trim plus bleed on every side.
    var pageSize: CGSize {
        CGSize(width: trimSize.width + 2 * bleedInset, height: trimSize.height + 2 * bleedInset)
    }

    /// Where the knife falls, inside `pageSize`.
    var trimRect: CGRect {
        CGRect(origin: CGPoint(x: bleedInset, y: bleedInset), size: trimSize)
    }

    /// Text-safe margin from the trim edge. 48 pt on A4 (DIFF-07's value), growing with the page so a
    /// 30 cm square does not look like an A4 page with a wide white border.
    var margin: CGFloat {
        (min(trimSize.width, trimSize.height) * 0.081).rounded()
    }

    /// The text-safe area, inside `pageSize`.
    var contentRect: CGRect {
        trimRect.insetBy(dx: margin, dy: margin)
    }

    /// Point size scale for type. A larger book is held further away and reads better slightly
    /// larger; the A4 book keeps DIFF-07's exact sizes.
    var typeScale: CGFloat {
        switch trim {
        case .a4Portrait, .a4Landscape: return 1
        case .square300:                return 1.2
        }
    }

    // MARK: - Pixels

    /// Pixels per point at `printDPI`.
    static var pixelsPerPoint: CGFloat { printDPI / 72 }

    /// The exact pixel size of one page image: trim plus bleed at `printDPI`. Rounded, because a
    /// print service reads the pixel count and the DPI tag and computes the physical size from them.
    var pixelSize: CGSize {
        CGSize(width: (pageSize.width * Self.pixelsPerPoint).rounded(),
               height: (pageSize.height * Self.pixelsPerPoint).rounded())
    }

    /// Long side of a photograph decoded for a slot of `fraction` of the page's long side. A slot is
    /// filled (`aspectRatio(.fill)`), so a photograph must cover the slot's long side whatever its own
    /// shape — hence the page's long side, not the slot's area.
    func imagePixelEdge(fractionOfPage fraction: CGFloat) -> CGFloat {
        let long = max(pixelSize.width, pixelSize.height)
        return (long * min(max(fraction, 0.2), 1)).rounded(.up)
    }

    // MARK: - Pagination
    //
    // DIFF-19 had per-format photos-per-page and a word budget for the day page here. DIFF-22's story
    // replaced both: photo pages follow `StoryPagination.photoRhythm` in every format, and the day
    // page no longer carries photographs for long notes to squeeze.
}

/// Everything the person chooses about a book, in one value the sheet edits and the renderer reads.
///
/// DIFF-22: `Codable`, and saved per journey (`BookOptionsStore`), because the family will make the
/// book again when more photographs arrive and must not have to choose everything twice. Choices
/// name photographs by id and days by number; one that no longer matches falls back to the default.
struct BookOptions: Equatable, Sendable, Codable {
    var format: BookFormat = .a4
    /// "Links to the journey": a small QR code on the cover and on each day's opening page. Off means
    /// the book carries no trace of them — not an empty box, not a caption, nothing.
    var includeLinks = false
    var includeMap = true
    /// At most this many photographs per day, taken in `sortOrder`; nil = every photograph. A journey
    /// of nine hundred photos makes a book nobody can order, and DIFF-04's accepted best-of already
    /// moves the chosen ones to the front, so a cap after curation is a best-of book.
    var maxPhotosPerDay: Int? = nil

    // MARK: Story (DIFF-22)

    /// Day numbers that continue the previous day's chapter instead of opening their own. A day off
    /// the route is never merged, and nothing merges into it.
    var mergedDays: Set<Int> = []
    /// The photograph opening each chapter, keyed by the chapter's first day number.
    var chapterHeroes: [Int: String] = [:]
    /// The day the highlight spread is about; nil = the highest point.
    var highlightDay: Int? = nil
    var highlightPhotoID: String? = nil
    var closingPhotoID: String? = nil
    /// "Who was there" and a dedication, printed on the closing page when not empty.
    var people = ""
    var dedication = ""

    init(format: BookFormat = .a4) { self.format = format }

    // Decoding tolerates fields added later, so an options blob saved by an older build still opens.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        format = try c.decodeIfPresent(BookFormat.self, forKey: .format) ?? .a4
        includeLinks = try c.decodeIfPresent(Bool.self, forKey: .includeLinks) ?? false
        includeMap = try c.decodeIfPresent(Bool.self, forKey: .includeMap) ?? true
        maxPhotosPerDay = try c.decodeIfPresent(Int.self, forKey: .maxPhotosPerDay)
        mergedDays = try c.decodeIfPresent(Set<Int>.self, forKey: .mergedDays) ?? []
        chapterHeroes = try c.decodeIfPresent([Int: String].self, forKey: .chapterHeroes) ?? [:]
        highlightDay = try c.decodeIfPresent(Int.self, forKey: .highlightDay)
        highlightPhotoID = try c.decodeIfPresent(String.self, forKey: .highlightPhotoID)
        closingPhotoID = try c.decodeIfPresent(String.self, forKey: .closingPhotoID)
        people = try c.decodeIfPresent(String.self, forKey: .people) ?? ""
        dedication = try c.decodeIfPresent(String.self, forKey: .dedication) ?? ""
    }
}

/// Book choices saved per journey on this device. Local on purpose: they are drafts of a gift, not
/// journey data, and nothing about them should sync to — or be published from — CloudKit.
enum BookOptionsStore {
    static func key(_ journeyID: String) -> String { "book.options.\(journeyID)" }

    static func load(journeyID: String, defaults: UserDefaults = .standard) -> BookOptions? {
        guard let data = defaults.data(forKey: key(journeyID)) else { return nil }
        return try? JSONDecoder().decode(BookOptions.self, from: data)
    }

    static func save(_ options: BookOptions, journeyID: String, defaults: UserDefaults = .standard) {
        guard let data = try? JSONEncoder().encode(options) else { return }
        defaults.set(data, forKey: key(journeyID))
    }
}
