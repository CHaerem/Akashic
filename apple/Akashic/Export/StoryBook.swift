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
///
/// DIFF-22 turned the DIFF-07 day-by-day template into a book that tells a story. The order is:
/// cover → opening spread (`.map` facing `.overview`) → chapters, each a photo-led
/// `.chapterOpening`, the day itself (`.dayOpening`) and photo pages of varying density → once in
/// the book, the highlight spread (`.highlightPhoto` facing `.highlightProfile`) → `.colophon`.
enum StoryPage: Equatable {
    /// Title page: journey name, country, date range, and the hero photograph if there is one.
    case cover(StoryCover)
    /// The whole route, drawn from an `MKMapSnapshotter` image rather than a live map. The left page
    /// of the opening spread.
    case map
    /// The right page of the opening spread: three headline numbers and the journey's own words.
    case overview(StoryOverview)
    /// A chapter's first page: one large photograph, the place, one sentence; numbers in the margin.
    case chapterOpening(StoryChapter)
    /// The day itself: its map zoomed to that day's leg, its profile, and the rest of its words.
    case dayOpening(StoryDay)
    /// Photographs continuing a chapter. The layout follows the count (1, 2, 3 or 4), and pagination
    /// varies the count so the book does not settle into a uniform grid.
    case photos(dayNumber: Int, photoIDs: [String])
    /// The highlight spread's left page: one photograph, edge to edge, no text at all.
    case highlightPhoto(photoID: String)
    /// The highlight spread's right page: the journey's profile with the highlight marked.
    case highlightProfile(StoryHighlight)
    /// Closing page: a calm photograph, the totals, who was there, a dedication, "made with Akashic".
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

/// The opening spread's numbers. Pre-formatted, like every value the pages print.
struct StoryOverview: Equatable {
    var headline: [StoryFigure]
    var dateRange: String
    var text: String
}

/// One number with its label, e.g. "4 985 m" / "Highest point".
struct StoryFigure: Equatable {
    var value: String
    var label: String
}

struct StoryChapter: Equatable {
    /// The days this chapter tells, in order. One by default; consecutive days the family merged.
    var dayNumbers: [Int]
    /// The place — the chapter's camp names.
    var title: String
    /// One sentence: the first of the chapter's own words.
    var sentence: String
    /// The real date (or date range), never a label that could contradict the day badge.
    var dateLabel: String?
    var heroPhotoID: String?
    /// Small, in the margin: the numbers do not lead the page any more.
    var figures: [StoryFigure]
    /// DIFF-19: the first day's link, printed as a QR code; nil with links off.
    var link: URL? = nil
}

struct StoryDay: Equatable {
    /// DIFF-19: the camp this page is about. Two camps can share a day number (a summit and the walk
    /// out on the same day), so anything keyed per page — the day's map — is keyed by this.
    var campID: String = ""
    var dayNumber: Int
    var name: String
    /// DIFF-22: the real date. Fixture and imported labels such as "Day 2" are trip days that can
    /// disagree with `dayNumber`, so they are never printed as they are.
    var dateLabel: String?
    var notes: String
    var highlights: [String]
    /// Pre-formatted so the page view does no locale work — and so the same strings the app shows
    /// are the strings the book shows.
    var stats: [(label: String, value: String)]
    /// DIFF-07 put two photographs here; since DIFF-22 the chapter opening and the photo pages carry
    /// them and this stays empty. Kept so a page can still be built with photos explicitly.
    var photoIDs: [String] = []
    /// DIFF-19: the route walked that day (`[lng, lat, ele?]`), so the page can carry its own map and
    /// elevation profile — a book page must not need the phone to make sense.
    var routeSegment: [RouteCoordinate] = []
    /// DIFF-19: this day's DIFF-18 link, printed as a QR code; nil with links off.
    var link: URL? = nil
    /// DIFF-22: whether the chapter opening already printed this day's first sentence, so the page
    /// starts after it instead of repeating it.
    var notesContinueChapter = false

    static func == (a: StoryDay, b: StoryDay) -> Bool {
        a.campID == b.campID && a.routeSegment == b.routeSegment && a.link == b.link
            && a.dayNumber == b.dayNumber && a.name == b.name && a.dateLabel == b.dateLabel
            && a.notes == b.notes && a.highlights == b.highlights && a.photoIDs == b.photoIDs
            && a.notesContinueChapter == b.notesContinueChapter
            && a.stats.map(\.label) == b.stats.map(\.label)
            && a.stats.map(\.value) == b.stats.map(\.value)
    }
}

/// The highlight spread's profile page.
struct StoryHighlight: Equatable {
    /// Where the highlight sits along the whole route, in km; nil when the journey has no route.
    var km: Double?
    var title: String
    var caption: String
    var dayNumber: Int
}

struct StoryColophon: Equatable {
    var totals: [(label: String, value: String)]
    var madeWith: String
    /// DIFF-22: one calm photograph to close on.
    var photoID: String? = nil
    /// DIFF-22: "who was there" and a dedication — the family's own words, both optional.
    var people: String = ""
    var dedication: String = ""

    static func == (a: StoryColophon, b: StoryColophon) -> Bool {
        a.madeWith == b.madeWith && a.photoID == b.photoID && a.people == b.people
            && a.dedication == b.dedication
            && a.totals.map(\.label) == b.totals.map(\.label)
            && a.totals.map(\.value) == b.totals.map(\.value)
    }
}

// MARK: - Pagination

/// Turns a journey into pages. Pure, deterministic, and the only part of the book with decisions in
/// it — which is why it lives apart from the drawing.
enum StoryPagination {

    /// The rhythm of photo pages: how many photographs each successive page holds. A single framed
    /// photograph, then a feature-and-pair, then a grid, then a pair — so a full page always lands
    /// between denser ones and no two neighbouring pages look alike. It runs on across chapters.
    static let photoRhythm = [3, 1, 4, 2]

    /// The most photographs one page holds.
    static var photosPerPhotoPage: Int { photoRhythm.max() ?? 4 }

    /// Paginate a journey — the DIFF-07 entry point, now the DIFF-22 story in A4.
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

    /// Paginate for a chosen format and the family's choices. `photosByDay` is supplied rather than
    /// derived so the caller can pass a *curated* selection.
    static func pages(journey: Journey,
                      photosByDay: [Int: [Photo]],
                      heroPhotoID: String?,
                      options: BookOptions,
                      unassigned: [Photo] = [],
                      formatter: StoryFormatting = StoryFormatting()) -> [StoryPage] {
        BookStory(journey: journey, photosByDay: photosByDay, heroPhotoID: heroPhotoID,
                  options: options, formatter: formatter, unassigned: unassigned).pages()
    }

    /// The stretch of route walked on `camp`'s day: from the previous camp's route vertex to this
    /// one's, by the same rule the globe uses to fly a day (`MapGeoMath.daySegment`), so the book's day
    /// map and the app's day camera frame the same leg. Elevation is kept when the route has it. Empty
    /// for a camp off the route (a safari lodge after a trek), whose "leg" would be a straight line.
    static func routeSegment(for camp: Camp, in journey: Journey) -> [RouteCoordinate] {
        let route = journey.route.coordinates
        guard let index = journey.camps.firstIndex(where: { $0.id == camp.id }), !route.isEmpty,
              BookStory.isOnRoute(camp, route: route) else {
            return []
        }
        let seg = MapGeoMath.daySegment(dayIndex: index, camps: journey.camps, route: route)
        let lo = min(seg.startIndex, seg.endIndex), hi = max(seg.startIndex, seg.endIndex)
        guard route.indices.contains(lo), route.indices.contains(hi) else { return [] }
        let segment = Array(route[lo ... hi]).filter { $0.count >= 2 }
        return isTrustworthy(segment, for: camp) ? segment : []
    }

    /// Fewest route points a printed leg may be drawn from.
    static let minimumLegPoints = 6
    /// How far a leg's own length may stray from the day's recorded distance before the leg is
    /// judged wrong rather than merely approximate.
    static let legLengthTolerance = 0.4

    /// Whether a leg's geometry is good enough to print as a map line and a profile. A handful of
    /// points, or a length far from the day's own distance, draws straight strokes and a profile
    /// that contradicts the number printed beside it — measured on the demo journey's day 3: 4
    /// points and 2.4 km against a recorded 7 km. A book cannot be corrected after printing, so such
    /// a day shows where it was (a pin on the route) instead of a leg that looks wrong.
    static func isTrustworthy(_ segment: [RouteCoordinate], for camp: Camp) -> Bool {
        guard segment.count >= minimumLegPoints else { return false }
        guard camp.dayDistance > 0 else { return true }
        var length = 0.0
        for i in 1 ..< segment.count {
            length += ExtendedStatsCalculator.distanceKm(lat1: segment[i - 1][1], lon1: segment[i - 1][0],
                                                         lat2: segment[i][1], lon2: segment[i][0])
        }
        return abs(length - camp.dayDistance) / camp.dayDistance <= legLengthTolerance
    }

    /// Every photo id the paginated book will draw, in page order — so the caller knows exactly
    /// which images to decode and never decodes one it will not use.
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
        case let .cover(cover):              return cover.heroPhotoID.map { [$0] } ?? []
        case let .chapterOpening(chapter):   return chapter.heroPhotoID.map { [$0] } ?? []
        case let .dayOpening(day):           return day.photoIDs
        case let .photos(_, ids):            return ids
        case let .highlightPhoto(id):        return [id]
        case let .colophon(colophon):        return colophon.photoID.map { [$0] } ?? []
        case .map, .overview, .highlightProfile: return []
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
        if let days = journeyDays(journey) {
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

// MARK: - Story formatting (DIFF-22)

extension StoryFormatting {

    /// The opening spread's three numbers: distance, highest point, days. Each only when known.
    func headline(_ journey: Journey) -> [StoryFigure] {
        var figures: [StoryFigure] = []
        let distance = journey.totalDistance ?? journey.stats.totalDistance
        if distance > 0 {
            figures.append(StoryFigure(value: Formatters.distanceKm(distance),
                                       label: String(localized: "Distance",
                                                     comment: "Story book totals: total distance for the journey.")))
        }
        if let summit = journey.summitElevation ?? journey.stats.highestPoint?.elevation, summit > 0 {
            figures.append(StoryFigure(value: Formatters.meters(summit),
                                       label: String(localized: "Highest point",
                                                     comment: "Story book totals: the journey's highest elevation.")))
        }
        if let days = journeyDays(journey) {
            figures.append(StoryFigure(value: "\(days)",
                                       label: String(localized: "Days",
                                                     comment: "Story book totals: how many days the journey lasted.")))
        }
        return figures
    }

    /// The first sentence of `text`, by the language's own sentence rules.
    func firstSentence(_ text: String) -> String {
        Self.sentences(text).first ?? ""
    }

    /// `text` after its first sentence — what a day page prints when its chapter opening already
    /// carried that sentence.
    static func afterFirstSentence(_ text: String) -> String {
        sentences(text).dropFirst().joined(separator: " ")
    }

    static func sentences(_ text: String) -> [String] {
        var result: [String] = []
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        trimmed.enumerateSubstrings(in: trimmed.startIndex..., options: .bySentences) { sentence, _, _, _ in
            if let s = sentence?.trimmingCharacters(in: .whitespacesAndNewlines), !s.isEmpty { result.append(s) }
        }
        return result
    }

    /// The place: the chapter's camp names, each once.
    func chapterTitle(_ camps: [Camp]) -> String {
        var seen = Set<String>()
        return camps.map(\.name).filter { seen.insert($0).inserted }.joined(separator: " – ")
    }

    /// The numbers a chapter puts in its margin: distance, ascent and descent summed over its days,
    /// and the altitude it ends at.
    func chapterFigures(_ camps: [Camp]) -> [StoryFigure] {
        var figures: [StoryFigure] = []
        let distance = camps.reduce(0) { $0 + $1.dayDistance }
        let up = camps.reduce(0) { $0 + $1.elevationGainFromPrevious }
        let down = camps.reduce(0) { $0 + $1.elevationLossFromPrevious }
        if distance > 0 {
            figures.append(StoryFigure(value: Formatters.distanceKm(distance),
                                       label: String(localized: "Distance", comment: "Story book day stats: distance walked that day.")))
        }
        if up > 0 {
            figures.append(StoryFigure(value: Formatters.meters(up),
                                       label: String(localized: "Ascent", comment: "Story book day stats: metres climbed that day.")))
        }
        if down > 0 {
            figures.append(StoryFigure(value: Formatters.meters(down),
                                       label: String(localized: "Descent", comment: "Story book day stats: metres descended that day.")))
        }
        if let last = camps.last, last.elevation > 0 {
            figures.append(StoryFigure(value: Formatters.meters(last.elevation),
                                       label: String(localized: "Altitude", comment: "Story book day stats: the camp's elevation.")))
        }
        return figures
    }

    /// The real date of the camps' day(s), or nil. Never the raw label: an imported label such as
    /// "Day 2" counts *trip* days and printed under the day badge "1" it contradicts it. A "Day N"
    /// (or "Day N–M") label is read as trip day N from the journey's start date; an ISO date is used
    /// as it is; with no label the camp's own `dayNumber` is the trip day. Anything else unreadable is
    /// left out rather than printed.
    func dateLabel(_ camps: [Camp], journey: Journey) -> String? {
        guard let dates = dates(camps, journey: journey), let first = dates.min(), let last = dates.max() else {
            return nil
        }
        if Self.utc.isDate(first, inSameDayAs: last) {
            let f = DateFormatter()
            f.setLocalizedDateFormatFromTemplate("EEEEdMMMMyyyy")
            f.timeZone = TimeZone(identifier: "UTC")
            return f.string(from: first)
        }
        return Formatters.dateRange(DateOnly.string(from: first), DateOnly.string(from: last))
    }

    /// The calendar days the camps were on, by the rules of `dateLabel`; nil when none is known.
    func dates(_ camps: [Camp], journey: Journey) -> [Date]? {
        guard let start = DateOnly.date(from: journey.dateStarted) else { return nil }
        var dates: [Date] = []
        for camp in camps {
            let label = camp.dateLabel?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            if let (first, last) = Self.tripDays(label) {
                for day in [first, last] {
                    if let d = Self.utc.date(byAdding: .day, value: day - 1, to: start) { dates.append(d) }
                }
            } else if let iso = DateOnly.date(from: label) {
                dates.append(iso)
            } else if label.isEmpty, let d = Self.utc.date(byAdding: .day, value: camp.dayNumber - 1, to: start) {
                dates.append(d)
            }
        }
        return dates.isEmpty ? nil : dates
    }

    /// How many days the journey lasted. The dates win over a stored count: the demo journey stores
    /// 4 (its trek days) while running 10–17 October with a safari after it, and a book printing
    /// "4 days" above "10–17 Oct" contradicts itself on its own page.
    func journeyDays(_ journey: Journey) -> Int? {
        if let start = DateOnly.date(from: journey.dateStarted), let end = DateOnly.date(from: journey.dateEnded),
           let span = Self.utc.dateComponents([.day], from: start, to: end).day, span >= 0 {
            return span + 1
        }
        if let days = journey.totalDays, days > 0 { return days }
        return journey.stats.duration > 0 ? journey.stats.duration : nil
    }

    /// The calendar day a photograph was taken, from its ISO-8601 `takenAt`.
    static func day(of photo: Photo) -> Date? {
        guard let taken = photo.takenAt else { return nil }
        let parsed = ISO8601Shared.date(from: taken) ?? DateOnly.date(from: String(taken.prefix(10)))
        return parsed.map { utc.startOfDay(for: $0) }
    }

    /// The title of a chapter of photographs only: its date, or "More photos" when undated.
    func photosOnlyTitle(_ date: Date?) -> String {
        guard let date else {
            return String(localized: "More photos", comment: "Photo book: title of a chapter of photographs that carry no date.")
        }
        let f = DateFormatter()
        f.setLocalizedDateFormatFromTemplate("EEEEdMMMMyyyy")
        f.timeZone = TimeZone(identifier: "UTC")
        return f.string(from: date)
    }

    /// "Day 2" → (2, 2); "Day 6-7" → (6, 7); "Day 5 (PM)" → (5, 5). nil when the label is not one.
    static func tripDays(_ label: String) -> (Int, Int)? {
        let pattern = #"^(?:day|dag)\s*(\d+)(?:\s*[-–]\s*(\d+))?"#
        guard let regex = try? NSRegularExpression(pattern: pattern, options: .caseInsensitive),
              let match = regex.firstMatch(in: label, range: NSRange(label.startIndex..., in: label)),
              let firstRange = Range(match.range(at: 1), in: label),
              let first = Int(label[firstRange]) else { return nil }
        let last = Range(match.range(at: 2), in: label).flatMap { Int(label[$0]) } ?? first
        return (first, max(first, last))
    }

    func highlightTitle(journey: Journey, camps: [Camp], isDefault: Bool) -> String {
        if isDefault, let top = journey.stats.highestPoint, top.elevation > 0 {
            return "\(top.name) · \(Formatters.meters(top.elevation))"
        }
        guard let camp = camps.max(by: { $0.elevation < $1.elevation }) else { return "" }
        return camp.elevation > 0 ? "\(camp.name) · \(Formatters.meters(camp.elevation))" : camp.name
    }

    static let utc: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "UTC")!
        return c
    }()
}
