import Foundation

/// DIFF-22 — the book's story: which pages come in which order, and why.
///
/// ## The shape, and the reason for each part
/// The DIFF-19 book was mechanically print-ready and read as a day-by-day template: every day the
/// same page, numbers first, then a uniform grid. A book someone keeps is built like a story, so:
///
/// * **Cover**, then an **opening spread**: the whole route on the left, three headline numbers and
///   the journey's own description on the right — what this was, before any detail.
/// * **Chapters.** One per day by default; consecutive days the family merges become one; a day off
///   the route (a safari after a trek) is always its own. A chapter *opens* with one large
///   photograph, the place and one sentence — the numbers move to the margin. Then the day itself:
///   its map zoomed to the leg, its profile, the rest of its words.
/// * **One highlight spread** — the highest point by default, or a day the family picks: a
///   full-bleed photograph with no text on a left page, facing the journey's profile with that point
///   marked. It is the only spread of its kind, so it lands.
/// * **Photo pages in a rhythm** (`StoryPagination.photoRhythm`) rather than a grid, so full pages,
///   pairs and grids alternate.
/// * **A closing page**: one calm photograph, the totals, who was there, a dedication.
///
/// ## Regenerating
/// Everything here is a pure function of the journey, its photographs and `BookOptions`. Choices
/// name photographs by id and days by number, so photographs added later (a relative's old phone)
/// flow into their chapters' photo pages, and a choice whose photograph has gone falls back to the
/// default instead of failing.
struct BookStory {
    let journey: Journey
    let photosByDay: [Int: [Photo]]
    let heroPhotoID: String?
    let options: BookOptions
    let formatter: StoryFormatting
    /// Photographs no day claimed (`PhotoDayMatcher`'s "unassigned"): typically the travel days
    /// either side of a trek, which have no camp. They are part of the journey, so the book keeps
    /// them — see `chapters()`.
    var unassigned: [Photo] = []

    /// A camp is on the route when it lies within this distance of it. A trek's camps sit on the
    /// track; a safari lodge two hundred kilometres away does not, and gets a chapter of its own.
    static let onRouteKm = 2.0

    /// Measured to the route's *segments*, not its vertices: a sparse track (a hand-drawn route, or
    /// a GPX thinned to a few hundred points) can have vertices kilometres apart, and a camp sitting
    /// on the line between two of them is on the route.
    static func isOnRoute(_ camp: Camp, route: [RouteCoordinate]) -> Bool {
        guard camp.coordinates.count >= 2 else { return false }
        let points = route.filter { $0.count >= 2 }
        guard let first = points.first else { return false }
        let lat0 = camp.coordinates[1] * .pi / 180
        // Local equirectangular projection in km around the camp — exact enough at 2 km.
        func xy(_ p: [Double]) -> (Double, Double) {
            ((p[0] - camp.coordinates[0]) * 111.32 * cos(lat0), (p[1] - camp.coordinates[1]) * 110.57)
        }
        if points.count == 1 {
            let (x, y) = xy(first)
            return (x * x + y * y).squareRoot() <= onRouteKm
        }
        for i in 1 ..< points.count {
            let (ax, ay) = xy(points[i - 1]), (bx, by) = xy(points[i])
            let dx = bx - ax, dy = by - ay
            let length2 = dx * dx + dy * dy
            let t = length2 > 0 ? max(0, min(1, -(ax * dx + ay * dy) / length2)) : 0
            let px = ax + t * dx, py = ay + t * dy
            if (px * px + py * py).squareRoot() <= onRouteKm { return true }
        }
        return false
    }

    // MARK: - Chapters

    struct Chapter {
        var dayNumbers: [Int]
        var camps: [Camp]
        var offRoute: Bool
        /// Photographs that belong here by date but to no day number of it (see `chapters()`).
        var extraPhotos: [Photo] = []
        /// For a chapter of photographs only: their date; nil when they carry none.
        var date: Date? = nil

        /// A day with no camp — a travel day, or photographs that could not be dated — told in
        /// photographs alone.
        var isPhotosOnly: Bool { camps.isEmpty }
    }

    /// Days grouped into chapters, in day order, with the journey's photographs that no camp claims
    /// placed by date.
    ///
    /// Measured on the demo journey, and the reason this exists: `PhotoDayMatcher` reads "day N" as
    /// trip day N, so a photograph from a travel day can land on a day number no camp has, or on no
    /// day at all — and the book used to drop both silently. A trip of 10–17 October with camps on
    /// five of those days is still an eight-day story. Such photographs join the chapter whose dates
    /// cover them, or get a chapter of their own at their place in time.
    func chapters() -> [Chapter] {
        var chapters = campChapters()
        let campDays = Set(journey.camps.map(\.dayNumber))
        let start = DateOnly.date(from: journey.dateStarted)

        // Photographs on a day number no camp has (the matcher's trip-day guess), and photographs no
        // day claimed: grouped by calendar day.
        var orphans = photosByDay.filter { !campDays.contains($0.key) }.flatMap { day, photos in
            photos.map { (photo: $0, fallback: start.flatMap { StoryFormatting.utc.date(byAdding: .day, value: day - 1, to: $0) }) }
        }
        orphans += unassigned.map { (photo: $0, fallback: nil) }
        var byDate: [Date?: [Photo]] = [:]
        for orphan in orphans where !orphan.photo.isVideo {
            let date = StoryFormatting.day(of: orphan.photo) ?? orphan.fallback
            byDate[date, default: []].append(orphan.photo)
        }

        let ranges = chapters.map { formatter.dates($0.camps, journey: journey) }
        for (date, photos) in byDate {
            if let date, let i = ranges.firstIndex(where: { r in r.map { $0.min()! ... $0.max()! }?.contains(date) ?? false }) {
                chapters[i].extraPhotos += photos
                continue
            }
            let chapter = Chapter(dayNumbers: [], camps: [], offRoute: true, extraPhotos: photos, date: date)
            // In time order among the day chapters; undated photographs close the story.
            let at = date.flatMap { d in
                chapters.firstIndex { c in
                    (c.isPhotosOnly ? c.date : formatter.dates(c.camps, journey: journey)?.min()).map { $0 > d } ?? false
                }
            } ?? chapters.count
            chapters.insert(chapter, at: at)
        }
        return chapters
    }

    /// The camps' days grouped into chapters, in day order.
    private func campChapters() -> [Chapter] {
        let route = journey.route.coordinates
        let days = Dictionary(grouping: journey.camps, by: \.dayNumber)
        var chapters: [Chapter] = []
        for day in days.keys.sorted() {
            let camps = journey.camps.filter { $0.dayNumber == day }   // journey order within a day
            let offRoute = !route.isEmpty && !camps.contains { Self.isOnRoute($0, route: route) }
            if options.mergedDays.contains(day), !offRoute, var last = chapters.last, !last.offRoute {
                last.dayNumbers.append(day)
                last.camps += camps
                chapters[chapters.count - 1] = last
            } else {
                chapters.append(Chapter(dayNumbers: [day], camps: camps, offRoute: offRoute))
            }
        }
        return chapters
    }

    /// A chapter's photographs, videos left out, in `sortOrder` — which already carries DIFF-04's
    /// best-of when the family accepted it — and capped per day when asked.
    func photos(for chapter: Chapter) -> [Photo] {
        let cap = { (photos: [Photo]) -> [Photo] in
            let sorted = photos.filter { !$0.isVideo }.sorted { $0.sortOrder < $1.sortOrder }
            return options.maxPhotosPerDay.map { Array(sorted.prefix($0)) } ?? sorted
        }
        return chapter.dayNumbers.flatMap { cap(photosByDay[$0] ?? []) } + cap(chapter.extraPhotos)
    }

    /// The day the highlight spread is about: the family's pick, else the day whose camp stands
    /// highest on the route.
    func highlightDay() -> Int? {
        let days = Set(journey.camps.map(\.dayNumber))
        if let picked = options.highlightDay, days.contains(picked) { return picked }
        let route = journey.route.coordinates
        let candidates = journey.camps.filter { route.isEmpty || Self.isOnRoute($0, route: route) }
        return candidates.max { $0.elevation < $1.elevation }?.dayNumber
    }

    // MARK: - Pages

    func pages() -> [StoryPage] {
        var pages: [StoryPage] = []
        let link: (Int?) -> URL? = { day in
            options.includeLinks ? AppInfo.journeyURL(slug: journey.slug, day: day) : nil
        }

        pages.append(.cover(StoryCover(title: journey.name, subtitle: journey.country,
                                       dateRange: formatter.dateRange(journey),
                                       heroPhotoID: heroPhotoID, link: link(nil))))
        if options.includeMap { pages.append(.map) }
        pages.append(.overview(StoryOverview(headline: formatter.headline(journey),
                                             dateRange: formatter.dateRange(journey),
                                             text: journey.description.trimmingCharacters(in: .whitespacesAndNewlines))))

        let chapters = chapters()
        let highlight = highlightDay()
        let closing = closingPhoto(chapters)
        var rhythm = 0
        var usedHighlight = false

        for chapter in chapters {
            var queue = photos(for: chapter).filter { $0.id != closing?.id }
            let hero = chapterHero(chapter, from: queue)
            queue.removeAll { $0.id == hero?.id }

            // The highlight photograph comes out of the chapter's queue before the photo pages are
            // laid out, so it appears once — on its spread.
            var highlightPhoto: Photo?
            if !usedHighlight, let day = highlight, chapter.dayNumbers.contains(day) {
                highlightPhoto = pickHighlightPhoto(from: queue, hero: hero)
                if let h = highlightPhoto { queue.removeAll { $0.id == h.id } }
            }

            let first = chapter.camps.first
            let sentence = first.map { formatter.firstSentence($0.notes) } ?? ""
            if chapter.isPhotosOnly {
                // A day without a camp: its date as the title, its photographs, nothing invented.
                pages.append(.chapterOpening(StoryChapter(
                    dayNumbers: [], title: formatter.photosOnlyTitle(chapter.date), sentence: "",
                    dateLabel: nil, heroPhotoID: hero?.id, figures: [], link: nil)))
            } else {
            pages.append(.chapterOpening(StoryChapter(
                dayNumbers: chapter.dayNumbers,
                title: formatter.chapterTitle(chapter.camps),
                sentence: sentence,
                dateLabel: formatter.dateLabel(chapter.camps, journey: journey),
                heroPhotoID: hero?.id,
                figures: formatter.chapterFigures(chapter.camps),
                link: chapter.dayNumbers.first.flatMap { link($0) })))
            }

            for (index, camp) in chapter.camps.enumerated() {
                // The chapter opening carries the first day's code; a later day in a merged chapter
                // gets its own on its page. A second camp on the same day does not repeat it.
                let opensItsDay = chapter.camps[..<index].allSatisfy { $0.dayNumber != camp.dayNumber }
                pages.append(.dayOpening(StoryDay(
                    campID: camp.id,
                    dayNumber: camp.dayNumber,
                    name: camp.name,
                    dateLabel: formatter.dateLabel([camp], journey: journey),
                    notes: camp.notes,
                    highlights: camp.highlights,
                    stats: formatter.dayStats(camp),
                    routeSegment: StoryPagination.routeSegment(for: camp, in: journey),
                    link: index > 0 && opensItsDay ? link(camp.dayNumber) : nil,
                    notesContinueChapter: index == 0 && !sentence.isEmpty)))
            }

            var photoPages: [StoryPage] = []
            while !queue.isEmpty {
                let count = min(StoryPagination.photoRhythm[rhythm % StoryPagination.photoRhythm.count], queue.count)
                rhythm += 1
                // 0 = a chapter of photographs only, whose pages carry no day label.
                photoPages.append(.photos(dayNumber: chapter.dayNumbers.first ?? 0, photoIDs: queue.prefix(count).map(\.id)))
                queue.removeFirst(count)
            }

            if let photo = highlightPhoto, let day = highlight {
                usedHighlight = true
                let spread: [StoryPage] = [.highlightPhoto(photoID: photo.id),
                                           .highlightProfile(highlightProfile(day: day))]
                // A spread is two facing pages: the photograph must fall on a left (even-numbered)
                // page. Place it after the day, or after the first photo page that makes it so.
                var placed = false
                for split in 0 ... photoPages.count where (pages.count + split + 1) % 2 == 0 {
                    pages += Array(photoPages[..<split]) + spread + Array(photoPages[split...])
                    placed = true
                    break
                }
                if !placed { pages += spread + photoPages }
            } else {
                pages += photoPages
            }
        }

        pages.append(.colophon(StoryColophon(totals: formatter.journeyTotals(journey),
                                             madeWith: formatter.madeWith,
                                             photoID: closing?.id,
                                             people: options.people.trimmingCharacters(in: .whitespacesAndNewlines),
                                             dedication: options.dedication.trimmingCharacters(in: .whitespacesAndNewlines))))
        return pages
    }

    // MARK: - Choices with defaults

    /// The family's pick for the chapter, else its first photograph — which is the best curated one
    /// when curation was accepted. Avoids repeating the cover photograph when there is another.
    func chapterHero(_ chapter: Chapter, from photos: [Photo]) -> Photo? {
        if let key = chapter.dayNumbers.first, let picked = options.chapterHeroes[key],
           let photo = photos.first(where: { $0.id == picked }) {
            return photo
        }
        return photos.first { $0.id != heroPhotoID } ?? photos.first
    }

    func pickHighlightPhoto(from queue: [Photo], hero: Photo?) -> Photo? {
        if let picked = options.highlightPhotoID, let photo = queue.first(where: { $0.id == picked }) {
            return photo
        }
        return queue.first
    }

    /// The closing page's photograph: the family's pick, else the last photograph of the last
    /// chapter that has more than one — so no chapter loses its only image to the colophon.
    func closingPhoto(_ chapters: [Chapter]) -> Photo? {
        let all = chapters.flatMap(photos(for:))
        if let picked = options.closingPhotoID, let photo = all.first(where: { $0.id == picked }) {
            return photo
        }
        for chapter in chapters.reversed() {
            let photos = photos(for: chapter)
            if photos.count > 1 { return photos.last }
        }
        return nil
    }

    func highlightProfile(day: Int) -> StoryHighlight {
        let route = journey.route.coordinates.filter { $0.count >= 2 }
        let camps = journey.camps.filter { $0.dayNumber == day }
        let isDefault = options.highlightDay == nil
        var km: Double?
        if route.count >= 2 {
            var cumulative = [0.0]
            for i in 1 ..< route.count {
                cumulative.append(cumulative[i - 1] + ExtendedStatsCalculator.distanceKm(
                    lat1: route[i - 1][1], lon1: route[i - 1][0], lat2: route[i][1], lon2: route[i][0]))
            }
            if isDefault, route.allSatisfy({ $0.count > 2 }),
               let top = route.indices.max(by: { route[$0][2] < route[$1][2] }) {
                km = cumulative[top]                    // the summit itself, as recorded
            } else if let camp = camps.first, camp.coordinates.count >= 2,
                      let nearest = route.indices.min(by: {
                          ExtendedStatsCalculator.distanceKm(lat1: camp.coordinates[1], lon1: camp.coordinates[0],
                                                             lat2: route[$0][1], lon2: route[$0][0])
                              < ExtendedStatsCalculator.distanceKm(lat1: camp.coordinates[1], lon1: camp.coordinates[0],
                                                                   lat2: route[$1][1], lon2: route[$1][0])
                      }) {
                km = cumulative[nearest]
            }
        }
        return StoryHighlight(km: km,
                              title: formatter.highlightTitle(journey: journey, camps: camps, isDefault: isDefault),
                              caption: formatter.dateLabel(camps, journey: journey) ?? "",
                              dayNumber: day)
    }
}
