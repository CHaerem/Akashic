import Foundation

/// DIFF-07 — the paginated model of a journey's printable story, resolved before any drawing.
///
/// ## Why a value model at all
/// The obvious implementation is "render `JourneyStoryView` with `ImageRenderer`", and it does not
/// work. Two reasons, both structural rather than fixable in passing:
///   * `AsyncImage` never resolves inside `ImageRenderer` — it needs a run loop the renderer does not
///     give it, so every photograph comes out blank.
///   * SwiftUI's `Map` renders empty for the same class of reason; a map page needs
///     `MKMapSnapshotter` and an image.
///
/// So the printable story is a **separate value-in/pixels-out tree**: everything it needs is decoded
/// and measured up front into this model, and the page views then take plain values and `UIImage`s.
/// That also makes pagination — the only part with real logic in it — pure and testable without a
/// renderer, a device, or a single byte of image data.
///
/// ## Why this is not just a nicety
/// The project's own thesis is "the photo book nobody gets around to making", and until now there
/// were zero lines of book code in 75k. A PDF is the honest version of that promise: it hands the
/// family something finished without this becoming a company that does paper, binding and shipping.

// MARK: - Page model

/// One page of the story. Deliberately an enum: the renderer must handle every kind exhaustively,
/// so adding a page type cannot silently produce a blank page.
enum StoryPage: Equatable {
    /// Title page: journey name, country, date range, and the hero photograph if there is one.
    case cover(StoryCover)
    /// A day's opening page: the day badge, its name, stats and the user's own notes.
    case dayOpening(StoryDay)
    /// A grid of photographs continuing a day. `dayNumber` repeats so the footer can stay oriented.
    case photos(dayNumber: Int, photoIDs: [String])
    /// The route, drawn from an `MKMapSnapshotter` image rather than a live map.
    case map
    /// Closing page: totals, and the "made with Akashic" line that is also the funnel.
    case colophon(StoryColophon)
}

struct StoryCover: Equatable {
    var title: String
    var subtitle: String
    var dateRange: String
    var heroPhotoID: String?
    /// DIFF-19: the whole journey's link, printed as a QR code. nil unless the book was made with
    /// "Links to the journey" on — and nil means the page carries no trace of a link at all.
    var link: URL? = nil
}

struct StoryDay: Equatable {
    /// DIFF-19: the camp this page is about. Two camps can share a day number (a summit and the walk
    /// out on the same day), so anything keyed per page — the day's map — is keyed by this.
    var campID: String = ""
    var dayNumber: Int
    var name: String
    var dateLabel: String?
    var notes: String
    var highlights: [String]
    /// Pre-formatted so the page view does no locale work — and so the same strings the app shows
    /// are the strings the book shows.
    var stats: [(label: String, value: String)]
    var photoIDs: [String]
    /// DIFF-19: the route walked that day (`[lng, lat, ele?]`), so the page can carry its own map and
    /// elevation profile — a book page must not need the phone to make sense.
    var routeSegment: [RouteCoordinate] = []
    /// DIFF-19: this day's DIFF-18 link, printed as a QR code; nil with links off.
    var link: URL? = nil

    static func == (a: StoryDay, b: StoryDay) -> Bool {
        a.campID == b.campID && a.routeSegment == b.routeSegment && a.link == b.link
            && a.dayNumber == b.dayNumber && a.name == b.name && a.dateLabel == b.dateLabel
            && a.notes == b.notes && a.highlights == b.highlights && a.photoIDs == b.photoIDs
            && a.stats.map(\.label) == b.stats.map(\.label)
            && a.stats.map(\.value) == b.stats.map(\.value)
    }
}

struct StoryColophon: Equatable {
    var totals: [(label: String, value: String)]
    var madeWith: String

    static func == (a: StoryColophon, b: StoryColophon) -> Bool {
        a.madeWith == b.madeWith
            && a.totals.map(\.label) == b.totals.map(\.label)
            && a.totals.map(\.value) == b.totals.map(\.value)
    }
}

// MARK: - Pagination

/// Turns a journey into pages. Pure, deterministic, and the only part of the book with decisions in
/// it — which is why it lives apart from the drawing.
enum StoryPagination {

    /// Photographs on a day's opening page, alongside the notes. Kept small: the opening page is
    /// carried by the writing, and a wall of thumbnails beside it reads as a contact sheet.
    static let photosOnOpeningPage = 2

    /// Photographs per continuation page. Six is two rows of three at a readable size on A4 — more
    /// and the book stops being something you look at and becomes something you scroll.
    static let photosPerPhotoPage = 6

    /// Paginate a journey. `photosByDay` is supplied rather than derived so the caller can pass a
    /// *curated* selection — DIFF-04's best-of is exactly the input this wants, and a 939-photo
    /// journey with 449 unique images produces a book nobody wants without it.
    static func pages(journey: Journey,
                      photosByDay: [Int: [Photo]],
                      heroPhotoID: String?,
                      includeMap: Bool,
                      formatter: StoryFormatting = StoryFormatting()) -> [StoryPage] {
        var options = BookOptions()
        options.includeMap = includeMap
        return pages(journey: journey, photosByDay: photosByDay, heroPhotoID: heroPhotoID,
                     options: options, formatter: formatter)
    }

    /// DIFF-19: paginate for a chosen format, with or without links. The A4 book with links off is
    /// exactly the DIFF-07 book plus each day's route segment.
    static func pages(journey: Journey,
                      photosByDay: [Int: [Photo]],
                      heroPhotoID: String?,
                      options: BookOptions,
                      formatter: StoryFormatting = StoryFormatting()) -> [StoryPage] {
        var pages: [StoryPage] = []
        let perPage = options.format.photosPerPhotoPage
        // A link is built only when asked for, so "links off" cannot leak one through a default.
        let link: (Int?) -> URL? = { day in
            options.includeLinks ? AppInfo.journeyURL(slug: journey.slug, day: day) : nil
        }

        pages.append(.cover(StoryCover(
            title: journey.name,
            subtitle: journey.country,
            dateRange: formatter.dateRange(journey),
            heroPhotoID: heroPhotoID,
            link: link(nil))))

        if options.includeMap { pages.append(.map) }

        for camp in journey.camps.sorted(by: { $0.dayNumber < $1.dayNumber }) {
            var dayPhotos = (photosByDay[camp.dayNumber] ?? [])
                .filter { !$0.isVideo }       // a video's first frame is not a photograph
                .sorted { $0.sortOrder < $1.sortOrder }
            // `sortOrder` already carries DIFF-04's best-of when the family accepted it, so the
            // first N are the chosen ones.
            if let cap = options.maxPhotosPerDay { dayPhotos = Array(dayPhotos.prefix(cap)) }
            // Long writing takes the room the two opening photographs would have had: the words are
            // never cut, so the photographs move to the day's photo pages instead of being squeezed.
            let words = camp.notes.count + camp.highlights.reduce(0) { $0 + $1.count + 40 }
            let openingCount = words > options.format.openingPageWordBudget ? 0 : photosOnOpeningPage
            let opening = Array(dayPhotos.prefix(openingCount))
            pages.append(.dayOpening(StoryDay(
                campID: camp.id,
                dayNumber: camp.dayNumber,
                name: camp.name,
                dateLabel: camp.dateLabel,
                notes: camp.notes,
                highlights: camp.highlights,
                stats: formatter.dayStats(camp),
                photoIDs: opening.map(\.id),
                routeSegment: routeSegment(for: camp, in: journey),
                link: link(camp.dayNumber))))

            // Only the photographs that did not fit the opening page continue.
            let remaining = Array(dayPhotos.dropFirst(opening.count))
            for chunk in stride(from: 0, to: remaining.count, by: perPage) {
                let slice = remaining[chunk ..< min(chunk + perPage, remaining.count)]
                pages.append(.photos(dayNumber: camp.dayNumber, photoIDs: slice.map(\.id)))
            }
        }

        pages.append(.colophon(StoryColophon(totals: formatter.journeyTotals(journey),
                                             madeWith: formatter.madeWith)))
        return pages
    }

    /// The stretch of route walked on `camp`'s day: from the previous camp's route vertex to this
    /// one's, by the same rule the globe uses to fly a day (`MapGeoMath.daySegment`), so the book's day
    /// map and the app's day camera frame the same leg. Elevation is kept when the route has it.
    static func routeSegment(for camp: Camp, in journey: Journey) -> [RouteCoordinate] {
        let route = journey.route.coordinates
        guard let index = journey.camps.firstIndex(where: { $0.id == camp.id }), !route.isEmpty else {
            return []
        }
        let seg = MapGeoMath.daySegment(dayIndex: index, camps: journey.camps, route: route)
        let lo = min(seg.startIndex, seg.endIndex), hi = max(seg.startIndex, seg.endIndex)
        guard route.indices.contains(lo), route.indices.contains(hi) else { return [] }
        return Array(route[lo ... hi]).filter { $0.count >= 2 }
    }

    /// Every photo id the paginated book will draw, in page order — so the caller knows exactly
    /// which images to decode and never decodes one it will not use. Decoding a 939-photo journey's
    /// worth of full-size images to draw sixty of them is the difference between a book and a jetsam.
    static func referencedPhotoIDs(_ pages: [StoryPage]) -> [String] {
        var seen = Set<String>()
        var ordered: [String] = []
        for id in pages.flatMap(photoIDs(on:)) where seen.insert(id).inserted {
            ordered.append(id)
        }
        return ordered
    }

    /// The photo ids one page draws. DIFF-19 renders page by page — a 300 dpi photograph is tens of
    /// megabytes decoded, so a book decodes one page's worth, draws it, and lets it go.
    static func photoIDs(on page: StoryPage) -> [String] {
        switch page {
        case let .cover(cover):    return cover.heroPhotoID.map { [$0] } ?? []
        case let .dayOpening(day): return day.photoIDs
        case let .photos(_, ids):  return ids
        case .map, .colophon:      return []
        }
    }
}

// MARK: - Formatting

/// The strings the book prints. Separated so pagination is testable without a locale, and so the
/// book and the app cannot drift into describing the same day differently.
struct StoryFormatting {
    var madeWith = String(localized: "Made with Akashic",
                          comment: "Story book colophon: the attribution line on the closing page.")

    func dateRange(_ journey: Journey) -> String {
        Formatters.dateRange(journey.dateStarted, journey.dateEnded) ?? ""
    }

    func dayStats(_ camp: Camp) -> [(label: String, value: String)] {
        var stats: [(String, String)] = []
        if camp.dayDistance > 0 {
            stats.append((String(localized: "Distance",
                                 comment: "Story book day stats: distance walked that day."),
                          Formatters.distanceKm(camp.dayDistance)))
        }
        if camp.elevationGainFromPrevious > 0 {
            stats.append((String(localized: "Ascent",
                                 comment: "Story book day stats: metres climbed that day."),
                          Formatters.meters(camp.elevationGainFromPrevious)))
        }
        if camp.elevationLossFromPrevious > 0 {
            stats.append((String(localized: "Descent",
                                 comment: "Story book day stats: metres descended that day."),
                          Formatters.meters(camp.elevationLossFromPrevious)))
        }
        stats.append((String(localized: "Altitude",
                             comment: "Story book day stats: the camp's elevation."),
                      Formatters.meters(camp.elevation)))
        return stats
    }

    func journeyTotals(_ journey: Journey) -> [(label: String, value: String)] {
        var totals: [(String, String)] = []
        // Every one of these is optional on `Journey`, and a book that prints "0 km" for a journey
        // whose distance was never computed is worse than one that omits the row.
        if let days = journey.totalDays, days > 0 {
            totals.append((String(localized: "Days",
                                  comment: "Story book totals: how many days the journey lasted."),
                           "\(days)"))
        }
        if let distance = journey.totalDistance, distance > 0 {
            totals.append((String(localized: "Distance",
                                  comment: "Story book totals: total distance for the journey."),
                           Formatters.distanceKm(distance)))
        }
        if let summit = journey.summitElevation, summit > 0 {
            totals.append((String(localized: "Highest point",
                                  comment: "Story book totals: the journey's highest elevation."),
                           Formatters.meters(summit)))
        }
        return totals
    }
}
