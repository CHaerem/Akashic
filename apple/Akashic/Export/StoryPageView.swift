import SwiftUI

/// DIFF-07 — the page views the PDF renderer draws. DIFF-19 — in any `BookFormat`. DIFF-22 — as a
/// story (see `BookStory` for the order and the reasons).
///
/// Every one of these takes **plain values and already-decoded `UIImage`s**. Nothing here loads,
/// fetches or awaits, because `ImageRenderer` is synchronous and gets no run loop: an `AsyncImage`
/// in this tree comes out blank, and a SwiftUI `Map` comes out empty. That constraint is the reason
/// this file exists separately from `JourneyStoryView` rather than the on-screen story being reused.
///
/// Print, not screen, drives the styling: white ground and dark ink regardless of appearance, because
/// this becomes a PDF someone may put on paper and the app's dark canvas would cost them a cartridge
/// and read as a mistake. That is a deliberate departure from `Theme`, not an oversight.
///
/// ## The book stands on its own
/// Every day carries its own map, elevation profile, numbers, words and photographs, so a reader with
/// no phone and no app has the whole day. The QR code, when the family chose links, is a bonus in the
/// outer bottom corner — never the only way to see something.
///
/// Geometry is in real points (1/72 inch) inside `format.pageSize`; photographs and backgrounds may
/// run into the bleed, text never leaves `format.contentRect`.
struct StoryPageView: View {
    let page: StoryPage
    let resolved: StoryPDFRenderer.Resolved
    let pageNumber: Int
    let pageCount: Int
    var format: BookFormat = .a4

    // Print palette. Deliberately literal rather than `Theme`: `Theme` adapts to the viewer's
    // appearance, and a page does not have one.
    static let ink = Color(red: 0.08, green: 0.08, blue: 0.12)
    static let inkSoft = Color(red: 0.42, green: 0.42, blue: 0.48)
    static let accent = Color(red: 0.29, green: 0.31, blue: 0.75)   // darkened for paper
    static let paper = Color.white
    static let rule = Color(red: 0.86, green: 0.86, blue: 0.89)

    private var content: CGRect { format.contentRect }
    private func type(_ size: CGFloat) -> CGFloat { size * format.typeScale }
    private var gap: CGFloat { (8 * format.typeScale).rounded() }

    /// A book opens with the cover on the right, so odd pages are right-hand pages and their outer
    /// edge is the right one.
    private var outerIsTrailing: Bool { pageNumber % 2 == 1 }

    var body: some View {
        ZStack(alignment: .topLeading) {
            Self.paper
            switch page {
            case let .cover(cover):              coverPage(cover)
            case .map:                           mapPage
            case let .overview(overview):        overviewPage(overview)
            case let .chapterOpening(chapter):   chapterPage(chapter)
            case let .dayOpening(day):           dayPage(day)
            case let .photos(day, ids):          photoPage(dayNumber: day, ids: ids)
            case let .highlightPhoto(id):        highlightPhotoPage(id)
            case let .highlightProfile(h):       highlightProfilePage(h)
            case let .colophon(colophon):        colophonPage(colophon)
            }
        }
        .frame(width: format.pageSize.width, height: format.pageSize.height, alignment: .topLeading)
        .clipped()
    }

    // MARK: - Layout metrics (shared with the renderer, which sizes map snapshots from them)

    /// The route map filling the opening spread's left page.
    nonisolated static func routeMapSize(_ format: BookFormat) -> CGSize {
        let c = format.contentRect
        return CGSize(width: c.width.rounded(), height: (c.height * 0.86).rounded())
    }

    /// A day's map on its page.
    nonisolated static func dayMapSize(_ format: BookFormat) -> CGSize {
        let c = format.contentRect
        switch format.trim {
        case .a4Landscape: return CGSize(width: (c.width * 0.52).rounded(), height: (c.height * 0.56).rounded())
        case .square300:   return CGSize(width: c.width.rounded(), height: (c.height * 0.4).rounded())
        case .a4Portrait:  return CGSize(width: c.width.rounded(), height: (c.height * 0.34).rounded())
        }
    }

    /// How much of the page's long side the largest photograph on `page` spans — what the renderer
    /// decodes photographs for. Generous on purpose: a filled slot crops, so the photograph must cover
    /// the slot whatever its own aspect.
    nonisolated static func slotFraction(for page: StoryPage, format: BookFormat) -> CGFloat {
        switch page {
        case .cover, .chapterOpening, .highlightPhoto: return 1
        case let .photos(_, ids):  return ids.count <= 1 ? 1 : ids.count == 3 ? 0.8 : 0.6
        case .colophon:            return 0.6
        case .dayOpening:          return 0.5
        case .map, .overview, .highlightProfile: return 0
        }
    }

    // MARK: - Cover

    @ViewBuilder
    private func coverPage(_ cover: StoryCover) -> some View {
        let hero = cover.heroPhotoID.flatMap { resolved.images[$0] }
        if format.trim == .a4Landscape {
            HStack(spacing: 0) {
                if let hero {
                    Self.filled(hero, width: format.pageSize.width * 0.55, height: format.pageSize.height)
                }
                coverTitle(cover)
                    .padding(.horizontal, format.margin)
                    .padding(.vertical, format.bleedInset + format.margin)
                    .padding(.trailing, format.bleedInset)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
            }
        } else {
            VStack(alignment: .leading, spacing: 0) {
                if let hero {
                    // Full bleed on three sides: the photograph is the cover.
                    Self.filled(hero, width: format.pageSize.width,
                                height: (format.pageSize.height * 0.6).rounded())
                }
                // The title block sits at the foot of the page, and the space above it is the
                // flexible part — so a long two-line title can never push the code off the page.
                Spacer(minLength: format.margin * 0.5)
                coverTitle(cover)
                    .padding(.horizontal, format.bleedInset + format.margin)
                    .padding(.bottom, format.bleedInset + format.margin)
            }
        }
    }

    private func coverTitle(_ cover: StoryCover) -> some View {
        HStack(alignment: .bottom, spacing: gap * 3) {
            VStack(alignment: .leading, spacing: 12 * format.typeScale) {
                Text(cover.title)
                    .font(.system(size: type(40), weight: .bold, design: .serif))
                    .foregroundStyle(Self.ink)
                    .fixedSize(horizontal: false, vertical: true)
                if !cover.subtitle.isEmpty {
                    Text(cover.subtitle)
                        .font(.system(size: type(19), design: .serif))
                        .foregroundStyle(Self.inkSoft)
                }
                if !cover.dateRange.isEmpty {
                    Text(cover.dateRange)
                        .font(.system(size: type(13), weight: .medium))
                        .tracking(1.4)
                        .textCase(.uppercase)
                        .foregroundStyle(Self.accent)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if let link = cover.link {
                linkMark(link, caption: Text("Scan to open this journey in Akashic",
                                             comment: "Photo book cover: caption beside the QR code that opens the whole journey in the app."),
                         trailing: true)
            }
        }
    }

    // MARK: - Opening spread

    private var mapPage: some View {
        VStack(alignment: .leading, spacing: gap * 1.5) {
            smallCaps(Text("The route"))
            if let snapshot = resolved.routeSnapshot {
                let size = Self.routeMapSize(format)
                Image(uiImage: snapshot)
                    .resizable()
                    .aspectRatio(contentMode: .fill)
                    .frame(width: size.width, height: size.height)
                    .clipped()
                    .overlay(Rectangle().stroke(Self.rule, lineWidth: 0.5))
            } else {
                // A route with fewer than two points, or a snapshotter failure. Says so rather than
                // printing an empty rectangle a reader would take for a broken export.
                Text("No route was recorded for this journey.")
                    .font(.system(size: type(12), design: .serif))
                    .foregroundStyle(Self.inkSoft)
            }
            Spacer(minLength: 0)
            footer(link: nil, caption: nil)
        }
        .frame(width: content.width, height: content.height, alignment: .topLeading)
        .offset(x: content.minX, y: content.minY)
    }

    private func overviewPage(_ overview: StoryOverview) -> some View {
        VStack(alignment: .leading, spacing: gap * 3) {
            Spacer(minLength: 0)
            ForEach(Array(overview.headline.enumerated()), id: \.offset) { _, figure in
                VStack(alignment: .leading, spacing: 2) {
                    Text(figure.value)
                        .font(.system(size: type(52), weight: .semibold, design: .serif))
                        .monospacedDigit()
                        .foregroundStyle(Self.ink)
                    smallCaps(Text(figure.label))
                }
            }
            if !overview.dateRange.isEmpty {
                Text(overview.dateRange)
                    .font(.system(size: type(12), weight: .medium))
                    .tracking(1.4).textCase(.uppercase)
                    .foregroundStyle(Self.accent)
            }
            if !overview.text.isEmpty {
                Rectangle().fill(Self.rule).frame(width: content.width * 0.2, height: 1)
                Text(overview.text)
                    .font(.system(size: type(14), design: .serif))
                    .lineSpacing(5 * format.typeScale)
                    .foregroundStyle(Self.ink)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: content.width * 0.78, alignment: .leading)
            }
            Spacer(minLength: 0)
            footer(link: nil, caption: nil)
        }
        .frame(width: content.width, height: content.height, alignment: .topLeading)
        .offset(x: content.minX, y: content.minY)
    }

    // MARK: - Chapter opening

    @ViewBuilder
    private func chapterPage(_ chapter: StoryChapter) -> some View {
        let hero = chapter.heroPhotoID.flatMap { resolved.images[$0] }
        let words = VStack(alignment: .leading, spacing: gap * 1.4) {
            // A chapter of photographs only has no day number; its date is its title.
            if !chapter.dayNumbers.isEmpty {
                (dayBadge(chapter.dayNumbers) + (chapter.dateLabel.map { Text(verbatim: "  ·  ") + Text($0) } ?? Text(verbatim: "")))
                    .font(.system(size: type(10), weight: .semibold))
                    .tracking(1.3).textCase(.uppercase)
                    .foregroundStyle(Self.accent)
            }
            Text(chapter.title)
                .font(.system(size: type(32), weight: .semibold, design: .serif))
                .foregroundStyle(Self.ink)
                .fixedSize(horizontal: false, vertical: true)
            if !chapter.sentence.isEmpty {
                Text(chapter.sentence)
                    .font(.system(size: type(16), design: .serif).italic())
                    .lineSpacing(4 * format.typeScale)
                    .foregroundStyle(Self.ink)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        VStack(alignment: .leading, spacing: 0) {
            if let hero {
                Self.filled(hero, width: format.pageSize.width, height: (format.pageSize.height * 0.62).rounded())
                Spacer(minLength: format.margin * 0.5)
                words.padding(.horizontal, format.bleedInset + format.margin)
                Spacer(minLength: gap * 2)
            } else {
                // No photograph: a typographic opener, the words in the middle of the page.
                Spacer(minLength: 0)
                words.padding(.horizontal, format.bleedInset + format.margin)
                Spacer(minLength: 0)
            }
            chapterMargin(chapter)
                .padding(.horizontal, format.bleedInset + format.margin)
                .padding(.bottom, format.bleedInset + format.margin)
        }
        .frame(width: format.pageSize.width, height: format.pageSize.height, alignment: .topLeading)
    }

    /// The chapter's numbers, small, along the foot of the page — present for whoever wants them,
    /// no longer leading the page.
    private func chapterMargin(_ chapter: StoryChapter) -> some View {
        ZStack(alignment: .bottom) {
            HStack(alignment: .bottom, spacing: 18 * format.typeScale) {
                ForEach(Array(chapter.figures.enumerated()), id: \.offset) { _, figure in
                    VStack(alignment: .leading, spacing: 1) {
                        Text(figure.label)
                            .font(.system(size: type(6.5), weight: .semibold))
                            .tracking(0.8).textCase(.uppercase)
                            .foregroundStyle(Self.inkSoft)
                        Text(figure.value)
                            .font(.system(size: type(10), weight: .medium))
                            .monospacedDigit()
                            .foregroundStyle(Self.ink)
                    }
                }
                Spacer(minLength: 0)
            }
            .frame(maxWidth: .infinity, alignment: outerIsTrailing ? .leading : .trailing)
            if let link = chapter.link, let first = chapter.dayNumbers.first {
                linkMark(link, caption: Text("Scan to open day \(first) in Akashic",
                                             comment: "Photo book day page: caption beside the QR code that opens this day in the app. The argument is the day number."),
                         trailing: outerIsTrailing)
                    .frame(maxWidth: .infinity, alignment: outerIsTrailing ? .trailing : .leading)
            }
        }
    }

    private func dayBadge(_ days: [Int]) -> Text {
        if let first = days.first, let last = days.last, first != last {
            return Text("Days \(first)–\(last)", comment: "Photo book chapter: the day numbers a merged chapter covers, e.g. \"Days 2–3\".")
        }
        return Text("Day \(days.first ?? 0)")
    }

    // MARK: - The day

    @ViewBuilder
    private func dayPage(_ day: StoryDay) -> some View {
        let map = resolved.daySnapshots[day.campID]
        let profile = ElevationProfileModel(coordinates: day.routeSegment).flatMap { $0.hasRelief ? $0 : nil }
        let notes = day.notesContinueChapter ? StoryFormatting.afterFirstSentence(day.notes) : day.notes
        VStack(alignment: .leading, spacing: gap * 1.5) {
            HStack(alignment: .firstTextBaseline) {
                Text(day.name)
                    .font(.system(size: type(20), weight: .semibold, design: .serif))
                    .foregroundStyle(Self.ink)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: gap)
                (Text("Day \(day.dayNumber)") + (day.dateLabel.map { Text(verbatim: "  ·  ") + Text($0) } ?? Text(verbatim: "")))
                    .font(.system(size: type(8.5), weight: .semibold))
                    .tracking(1.1).textCase(.uppercase)
                    .foregroundStyle(Self.accent)
            }
            if format.trim == .a4Landscape {
                HStack(alignment: .top, spacing: gap * 3) {
                    VStack(alignment: .leading, spacing: gap) {
                        dayMap(map)
                        if let profile {
                            BookElevationProfile(model: profile, typeScale: format.typeScale)
                                .frame(height: (content.height * 0.2).rounded())
                        }
                    }
                    .frame(width: Self.dayMapSize(format).width)
                    VStack(alignment: .leading, spacing: gap * 2) {
                        dayStats(day)
                        dayWords(notes: notes, highlights: day.highlights)
                        Spacer(minLength: 0)
                    }
                }
            } else {
                dayMap(map)
                if let profile {
                    BookElevationProfile(model: profile, typeScale: format.typeScale)
                        .frame(height: (content.height * 0.14).rounded())
                }
                dayStats(day)
                dayWords(notes: notes, highlights: day.highlights)
            }
            Spacer(minLength: 0)
            footer(link: day.link, caption: Text("Scan to open day \(day.dayNumber) in Akashic",
                                                 comment: "Photo book day page: caption beside the QR code that opens this day in the app. The argument is the day number."))
        }
        .frame(width: content.width, height: content.height, alignment: .topLeading)
        .offset(x: content.minX, y: content.minY)
    }

    @ViewBuilder
    private func dayStats(_ day: StoryDay) -> some View {
        if !day.stats.isEmpty {
            VStack(alignment: .leading, spacing: gap) {
                HStack(spacing: 22 * format.typeScale) {
                    ForEach(Array(day.stats.enumerated()), id: \.offset) { _, stat in
                        VStack(alignment: .leading, spacing: 1) {
                            Text(stat.label)
                                .font(.system(size: type(7), weight: .semibold))
                                .tracking(0.9).textCase(.uppercase)
                                .foregroundStyle(Self.inkSoft)
                            Text(stat.value)
                                .font(.system(size: type(12), weight: .medium))
                                .monospacedDigit()
                                .foregroundStyle(Self.ink)
                        }
                    }
                }
                Rectangle().fill(Self.rule).frame(height: 1)
            }
        }
    }

    /// The family's own words. They are the point of the book, so they get the most readable face on
    /// the page and are never truncated.
    @ViewBuilder
    private func dayWords(notes: String, highlights: [String]) -> some View {
        if !notes.isEmpty {
            Text(notes)
                .font(.system(size: type(13), design: .serif))
                .lineSpacing(4 * format.typeScale)
                .foregroundStyle(Self.ink)
                .fixedSize(horizontal: false, vertical: true)
                .layoutPriority(2)
        }
        if !highlights.isEmpty {
            VStack(alignment: .leading, spacing: 4 * format.typeScale) {
                ForEach(Array(highlights.enumerated()), id: \.offset) { _, highlight in
                    HStack(alignment: .top, spacing: 6) {
                        Text("—").foregroundStyle(Self.accent)
                        Text(highlight)
                            .font(.system(size: type(12), design: .serif))
                            .foregroundStyle(Self.ink)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
            .layoutPriority(1)
        }
    }

    @ViewBuilder
    private func dayMap(_ map: UIImage?) -> some View {
        if let map {
            let size = Self.dayMapSize(format)
            Image(uiImage: map)
                .resizable()
                .aspectRatio(contentMode: .fill)
                .frame(width: size.width, height: size.height)
                .clipped()
                .overlay(Rectangle().stroke(Self.rule, lineWidth: 0.5))
        }
    }

    // MARK: - Photo pages

    /// One to four photographs. The layout follows the count, and pagination varies the count:
    /// one photograph is shown whole, at its own shape, with its caption; two share the page; three
    /// are a feature over a pair; four a grid.
    private func photoPage(dayNumber: Int, ids: [String]) -> some View {
        let photos = ids.compactMap { id in resolved.images[id].map { (id: id, image: $0) } }
        return VStack(alignment: .leading, spacing: gap) {
            if dayNumber > 0 { smallCaps(Text("Day \(dayNumber)")) }
            GeometryReader { geo in
                photoLayout(photos.map(\.image), in: geo.size)
            }
            if photos.count == 1, let caption = resolved.captions[photos[0].id], !caption.isEmpty {
                Text(caption)
                    .font(.system(size: type(10), design: .serif).italic())
                    .foregroundStyle(Self.inkSoft)
                    .fixedSize(horizontal: false, vertical: true)
            }
            footer(link: nil, caption: nil)
        }
        .frame(width: content.width, height: content.height, alignment: .topLeading)
        .offset(x: content.minX, y: content.minY)
    }

    @ViewBuilder
    private func photoLayout(_ images: [UIImage], in size: CGSize) -> some View {
        let wide = size.width > size.height * 1.15
        switch images.count {
        case 0:
            EmptyView()
        case 1:
            Image(uiImage: images[0])
                .resizable().interpolation(.high)
                .aspectRatio(contentMode: .fit)
                .frame(width: size.width, height: size.height)
        case 2:
            if wide {
                HStack(spacing: gap) {
                    ForEach(0 ..< 2, id: \.self) { i in
                        Self.filled(images[i], width: (size.width - gap) / 2, height: size.height)
                    }
                }
            } else {
                VStack(spacing: gap) {
                    ForEach(0 ..< 2, id: \.self) { i in
                        Self.filled(images[i], width: size.width, height: (size.height - gap) / 2)
                    }
                }
            }
        case 3:
            VStack(spacing: gap) {
                Self.filled(images[0], width: size.width, height: (size.height - gap) * 0.62)
                HStack(spacing: gap) {
                    ForEach(1 ..< 3, id: \.self) { i in
                        Self.filled(images[i], width: (size.width - gap) / 2, height: (size.height - gap) * 0.38)
                    }
                }
            }
        default:
            let columns = 2
            let rows = Int((Double(images.count) / Double(columns)).rounded(.up))
            let cellW = (size.width - gap * CGFloat(columns - 1)) / CGFloat(columns)
            let cellH = (size.height - gap * CGFloat(rows - 1)) / CGFloat(rows)
            VStack(spacing: gap) {
                ForEach(0 ..< rows, id: \.self) { row in
                    HStack(spacing: gap) {
                        ForEach(row * columns ..< min(row * columns + columns, images.count), id: \.self) { i in
                            Self.filled(images[i], width: cellW, height: cellH)
                        }
                    }
                }
            }
        }
    }

    // MARK: - Highlight spread

    /// Edge to edge, into the bleed, and nothing else: no number, no caption. The one page of its
    /// kind in the book.
    @ViewBuilder
    private func highlightPhotoPage(_ id: String) -> some View {
        if let image = resolved.images[id] {
            Self.filled(image, width: format.pageSize.width, height: format.pageSize.height)
        }
    }

    private func highlightProfilePage(_ highlight: StoryHighlight) -> some View {
        VStack(alignment: .leading, spacing: gap * 1.5) {
            Spacer(minLength: 0)
            Text(highlight.title)
                .font(.system(size: type(30), weight: .semibold, design: .serif))
                .foregroundStyle(Self.ink)
                .fixedSize(horizontal: false, vertical: true)
            (Text("Day \(highlight.dayNumber)") + (highlight.caption.isEmpty ? Text(verbatim: "") : Text(verbatim: "  ·  ") + Text(highlight.caption)))
                .font(.system(size: type(10), weight: .semibold))
                .tracking(1.3).textCase(.uppercase)
                .foregroundStyle(Self.accent)
            if let profile = resolved.routeProfile {
                BookElevationProfile(model: profile, typeScale: format.typeScale,
                                     dayMarks: resolved.routeDayMarks, highlightKm: highlight.km)
                    .frame(height: (content.height * 0.42).rounded())
                    .padding(.top, gap * 2)
            }
            Spacer(minLength: 0)
            footer(link: nil, caption: nil)
        }
        .frame(width: content.width, height: content.height, alignment: .topLeading)
        .offset(x: content.minX, y: content.minY)
    }

    // MARK: - Closing page

    private func colophonPage(_ colophon: StoryColophon) -> some View {
        let photo = colophon.photoID.flatMap { resolved.images[$0] }
        return VStack(alignment: .center, spacing: gap * 2) {
            if let photo {
                Self.filled(photo, width: content.width, height: (content.height * 0.46).rounded())
                    .padding(.bottom, gap)
            } else {
                Spacer(minLength: 0)
            }
            if !colophon.dedication.isEmpty {
                Text(colophon.dedication)
                    .font(.system(size: type(15), design: .serif).italic())
                    .multilineTextAlignment(.center)
                    .foregroundStyle(Self.ink)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: content.width * 0.8)
            }
            if !colophon.people.isEmpty {
                VStack(spacing: 3) {
                    smallCaps(Text("Who was there", comment: "Photo book closing page: label above the names of the people on the journey."))
                    Text(colophon.people)
                        .font(.system(size: type(13), design: .serif))
                        .multilineTextAlignment(.center)
                        .foregroundStyle(Self.ink)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            HStack(spacing: 28 * format.typeScale) {
                ForEach(Array(colophon.totals.enumerated()), id: \.offset) { _, total in
                    VStack(spacing: 2) {
                        Text(total.value)
                            .font(.system(size: type(15), weight: .medium, design: .serif))
                            .monospacedDigit()
                            .foregroundStyle(Self.ink)
                        smallCaps(Text(total.label))
                    }
                }
            }
            .padding(.top, gap)
            Spacer(minLength: 0)
            Text(colophon.madeWith)
                .font(.system(size: type(9)))
                .foregroundStyle(Self.accent)
            footer(link: nil, caption: nil)
        }
        .frame(width: content.width, height: content.height, alignment: .top)
        .offset(x: content.minX, y: content.minY)
    }

    // MARK: - Footer and links

    /// Page number, centred; with a link, the QR code in the outer bottom corner and its caption on
    /// the inner side of it.
    private func footer(link: URL?, caption: Text?) -> some View {
        ZStack(alignment: .bottom) {
            Text("\(pageNumber) / \(pageCount)")
                .font(.system(size: type(8)))
                .monospacedDigit()
                .foregroundStyle(Self.inkSoft)
                .frame(maxWidth: .infinity, alignment: .center)
            if let link, let caption {
                linkMark(link, caption: caption, trailing: outerIsTrailing)
                    .frame(maxWidth: .infinity, alignment: outerIsTrailing ? .trailing : .leading)
            }
        }
        .padding(.top, gap)
    }

    /// The QR code and its caption. With no code (an unencodable link), nothing — never a blank box.
    @ViewBuilder
    private func linkMark(_ link: URL, caption: Text, trailing: Bool) -> some View {
        if let code = BookQRCode(payload: link.absoluteString) {
            let edge = BookQRCodeView.outerEdge(for: code)
            let label = caption
                .font(.system(size: type(7.5)))
                .foregroundStyle(Self.inkSoft)
                .multilineTextAlignment(trailing ? .trailing : .leading)
                .frame(width: edge * 1.3, alignment: trailing ? .trailing : .leading)
                .fixedSize(horizontal: false, vertical: true)
            HStack(alignment: .bottom, spacing: 0) {
                if trailing { label.padding(.bottom, edge * 0.12) }
                BookQRCodeView(code: code, ink: Self.ink).frame(width: edge, height: edge)
                if !trailing { label.padding(.bottom, edge * 0.12) }
            }
            // The quiet zone sits inside the frame, so pull the code out to the text margin.
            .padding(trailing ? .trailing : .leading, -edge * CGFloat(BookQRCode.quietZoneModules)
                     / CGFloat(code.size + 2 * BookQRCode.quietZoneModules))
            .padding(.bottom, -edge * CGFloat(BookQRCode.quietZoneModules)
                     / CGFloat(code.size + 2 * BookQRCode.quietZoneModules))
        }
    }

    // MARK: - Pieces

    private func smallCaps(_ text: Text) -> some View {
        text
            .font(.system(size: type(8.5), weight: .semibold))
            .tracking(1.1).textCase(.uppercase)
            .foregroundStyle(Self.inkSoft)
    }

    /// A photograph filling an exact box, cropped from the centre.
    static func filled(_ image: UIImage, width: CGFloat, height: CGFloat) -> some View {
        Image(uiImage: image)
            .resizable()
            .interpolation(.high)
            .aspectRatio(contentMode: .fill)
            .frame(width: max(width, 0), height: max(height, 0))
            .clipped()
    }
}

/// A print elevation profile: the route's height against distance, with its lowest and highest
/// points labelled and, for the whole journey, a marker per day. Vector, drawn with `Canvas`, so it
/// is sharp in the PDF at any size.
struct BookElevationProfile: View {
    let model: ElevationProfileModel
    var typeScale: CGFloat = 1
    /// Where each day ends, in km along the route. Empty on a day page, whose profile is one leg.
    var dayMarks: [(dayNumber: Int, km: Double)] = []
    /// DIFF-22: the highlight spread's point, marked with a line and a larger dot.
    var highlightKm: Double? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: 3 * typeScale) {
            Canvas { context, size in draw(context, size: size) }
            HStack {
                Text(Formatters.distanceKm(0))
                Spacer()
                Text(Formatters.distanceKm(model.totalDist))
            }
            .font(.system(size: 7 * typeScale))
            .monospacedDigit()
            .foregroundStyle(StoryPageView.inkSoft)
        }
        .accessibilityHidden(true)
    }

    private func draw(_ context: GraphicsContext, size: CGSize) {
        let labelWidth = 34 * typeScale
        let plot = CGRect(x: labelWidth, y: 6 * typeScale, width: max(size.width - labelWidth, 1),
                          height: max(size.height - 12 * typeScale, 1))
        let span = max(model.maxEle - model.minEle, 1)
        let lo = model.minEle - span * 0.08, hi = model.maxEle + span * 0.08
        func point(dist: Double, ele: Double) -> CGPoint {
            CGPoint(x: plot.minX + plot.width * CGFloat(model.totalDist > 0 ? dist / model.totalDist : 0),
                    y: plot.maxY - plot.height * CGFloat((ele - lo) / (hi - lo)))
        }
        var line = Path()
        for (i, p) in model.points.enumerated() {
            let pt = point(dist: p.dist, ele: p.ele)
            i == 0 ? line.move(to: pt) : line.addLine(to: pt)
        }
        var area = line
        if let first = model.points.first, let last = model.points.last {
            area.addLine(to: CGPoint(x: point(dist: last.dist, ele: lo).x, y: plot.maxY))
            area.addLine(to: CGPoint(x: point(dist: first.dist, ele: lo).x, y: plot.maxY))
            area.closeSubpath()
        }
        context.fill(area, with: .color(StoryPageView.accent.opacity(0.12)))
        context.stroke(line, with: .color(StoryPageView.accent),
                       style: StrokeStyle(lineWidth: 1.4 * typeScale, lineJoin: .round))

        // Lowest and highest, on the left.
        for ele in [model.maxEle, model.minEle] {
            let y = point(dist: 0, ele: ele).y
            context.stroke(Path { $0.move(to: CGPoint(x: plot.minX, y: y)); $0.addLine(to: CGPoint(x: plot.maxX, y: y)) },
                           with: .color(StoryPageView.rule), lineWidth: 0.5)
            context.draw(Text(Formatters.meters(Int(ele.rounded())))
                            .font(.system(size: 7 * typeScale)).monospacedDigit()
                            .foregroundStyle(StoryPageView.inkSoft),
                         at: CGPoint(x: plot.minX - 4, y: y), anchor: .trailing)
        }

        if let km = highlightKm {
            let pt = point(dist: km, ele: elevation(atKm: km))
            context.stroke(Path { $0.move(to: CGPoint(x: pt.x, y: plot.minY - 4)); $0.addLine(to: CGPoint(x: pt.x, y: plot.maxY)) },
                           with: .color(StoryPageView.accent.opacity(0.5)),
                           style: StrokeStyle(lineWidth: 0.8 * typeScale, dash: [2 * typeScale, 2 * typeScale]))
            let r = 4.5 * typeScale
            context.fill(Path(ellipseIn: CGRect(x: pt.x - r, y: pt.y - r, width: 2 * r, height: 2 * r)),
                         with: .color(StoryPageView.accent))
            context.stroke(Path(ellipseIn: CGRect(x: pt.x - r, y: pt.y - r, width: 2 * r, height: 2 * r)),
                           with: .color(.white), lineWidth: 1.2 * typeScale)
        }

        // Each mark sits on the line itself: the camp's own recorded altitude and the track's can
        // disagree by tens of metres, and a dot floating off the line reads as a mistake.
        var placed: [CGFloat] = []
        for mark in dayMarks.sorted(by: { $0.km < $1.km }) {
            let pt = point(dist: mark.km, ele: elevation(atKm: mark.km))
            // Two camps on the same spot (a summit and the walk out start together) get one label.
            if placed.contains(where: { abs($0 - pt.x) < 10 * typeScale }) { continue }
            placed.append(pt.x)
            let r = 2.2 * typeScale
            context.fill(Path(ellipseIn: CGRect(x: pt.x - r, y: pt.y - r, width: 2 * r, height: 2 * r)),
                         with: .color(StoryPageView.accent))
            context.draw(Text("\(mark.dayNumber)")
                            .font(.system(size: 7 * typeScale, weight: .semibold))
                            .foregroundStyle(StoryPageView.ink),
                         at: CGPoint(x: pt.x, y: pt.y - r - 2), anchor: .bottom)
        }
    }

    /// The track's elevation at `km`, interpolated between samples.
    private func elevation(atKm km: Double) -> Double {
        guard let after = model.points.firstIndex(where: { $0.dist >= km }) else {
            return model.points.last?.ele ?? 0
        }
        guard after > 0 else { return model.points[0].ele }
        let a = model.points[after - 1], b = model.points[after]
        let t = b.dist > a.dist ? (km - a.dist) / (b.dist - a.dist) : 0
        return a.ele + (b.ele - a.ele) * t
    }
}
