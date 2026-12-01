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
struct BookFormat: Equatable, Hashable, Sendable {

    enum Trim: String, CaseIterable, Identifiable, Sendable {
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

    /// Photographs on a continuation page. Four in a 2 × 2 on the square, so each still prints about
    /// 13 cm wide; six (3 × 2) on A4, where DIFF-07's choice stands.
    var photosPerPhotoPage: Int {
        switch trim {
        case .square300:                return 4
        case .a4Portrait, .a4Landscape: return 6
        }
    }

    /// Characters of notes and highlights a day's opening page holds alongside its map, profile and
    /// two photographs. Measured against the sample pages rather than derived: past this the
    /// photographs shrink to a strip, so pagination sends them to the photo pages instead.
    var openingPageWordBudget: Int {
        switch trim {
        case .square300:   return 650
        case .a4Portrait:  return 600
        case .a4Landscape: return 700
        }
    }

    /// Columns for a photo page holding `count` photographs.
    func photoColumns(for count: Int) -> Int {
        switch count {
        case ...1: return 1
        case 2:    return trim == .a4Portrait ? 1 : 2
        case 3, 4: return 2
        default:   return trim == .a4Portrait ? 2 : 3
        }
    }
}

/// Everything the person chooses about a book, in one value the sheet edits and the renderer reads.
struct BookOptions: Equatable, Sendable {
    var format: BookFormat = .a4
    /// "Links to the journey": a small QR code on the cover and on each day's opening page. Off means
    /// the book carries no trace of them — not an empty box, not a caption, nothing.
    var includeLinks = false
    var includeMap = true
    /// At most this many photographs per day, taken in `sortOrder`; nil = every photograph. A journey
    /// of nine hundred photos makes a book nobody can order, and DIFF-04's accepted best-of already
    /// moves the chosen ones to the front, so a cap after curation is a best-of book.
    var maxPhotosPerDay: Int? = nil
}
