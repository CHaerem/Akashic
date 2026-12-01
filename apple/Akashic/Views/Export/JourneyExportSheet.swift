import SwiftUI

/// "Export journey" sheet: builds the archive off the main actor, reports progress, then hands
/// the file to the system share sheet (Files, AirDrop, Mail — wherever the user wants it).
///
/// DIFF-19: it also makes the photo book — a print-ready PDF and one image per page — which until
/// then existed only in tests, with no way for a family to reach it.
struct JourneyExportSheet: View {
    let journey: Journey

    @EnvironmentObject private var store: JourneyStore
    @Environment(\.dismiss) private var dismiss

    @State private var phase: Phase = .idle
    @State private var includePhotos = true

    @State private var book = BookOptions(format: BookFormat(trim: .square300, bleed: true))
    /// Whether `book` has been loaded from what this journey's last book saved (DIFF-22), so the
    /// initial default is never written over the saved choices.
    @State private var bookLoaded = false
    @State private var bookPhase: BookPhase = .idle

    private enum BookPhase {
        case idle
        case working(Double)
        case done(BookExport)
        case failed(String)
    }

    /// Choices for "Photos per day". nil = all of them.
    private static let photoCaps: [Int?] = [nil, 4, 8, 12, 20]

    private enum Phase: Equatable {
        case idle
        case working(Double)
        case done(URL, photoCount: Int, missing: Int)
        case failed(String)
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Toggle("Include original photos", isOn: $includePhotos)
                        .disabled(isWorking)
                        // QUA-24: the footer below is the whole warning that this makes the archive
                        // large, and a `Section` footer is announced separately from the control it
                        // qualifies — as a hint it arrives while the toggle still has focus, which is
                        // before the decision rather than after it.
                        .accessibilityHint(includePhotos
                                           ? "The archive will contain the full-resolution files and can be large"
                                           : "The archive will contain only the route and the text")
                } footer: {
                    Text(includePhotos
                         ? "The full-resolution files, exactly as they were taken. This can be large."
                         : "Only the route and the text — small, and quick to share.")
                }

                Section {
                    switch phase {
                    case .idle:
                        // Export is never paywalled (plan §5: the free tier's one journey is fully
                        // finishable) — owned or shared-in, free or Complete, export is always on.
                        Button {
                            Task { await runExport() }
                        } label: {
                            Label("Create export", systemImage: "square.and.arrow.up.on.square")
                        }

                    case .working(let fraction):
                        VStack(alignment: .leading, spacing: 8) {
                            ProgressView(value: fraction)
                            Text("Packaging…")
                                .font(.caption)
                                .foregroundStyle(Theme.textSecondary)
                        }
                        // A determinate bar and its caption, announced as one thing: an export that
                        // includes originals can take minutes, and "in progress" with no subject is
                        // indistinguishable from a stuck sheet.
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel("Packaging the export")
                        .accessibilityValue(Text("\(Int((fraction * 100).rounded())) percent"))

                    case .done(let url, let photoCount, let missing):
                        ShareLink(item: url) {
                            Label("Save or share", systemImage: "square.and.arrow.up")
                        }
                        .accessibilityHint("Opens the share sheet so you can save the archive or send it")
                        VStack(alignment: .leading, spacing: 4) {
                            // Plural-varied in the catalogue, not by appending an "s" at the call
                            // site: the old form baked English morphology into the view and no
                            // translation could reach it.
                            Text("\(photoCount) photos included")
                                .font(.caption)
                                .foregroundStyle(Theme.textSecondary)
                            if missing > 0 {
                                Text("\(missing) photos could not be included — their files are not on this device yet.")
                                    .font(.caption)
                                    .foregroundStyle(Theme.warning)
                            }
                        }

                    case .failed(let message):
                        Text(message)
                            .font(.footnote)
                            .foregroundStyle(Theme.warning)
                        Button("Try again") { phase = .idle }
                            .accessibilityLabel("Try the export again")
                    }
                } header: {
                    Text("Export")
                } footer: {
                    Text("A .zip containing route.gpx, journey.json and the photos. Everything opens without Akashic.")
                }

                // Below the archive, not above it: SHIP-03's store screenshot shows this sheet at the
                // medium detent and is about the archive's "no lock-in" line.
                bookSection
            }
            .scrollContentBackground(.hidden)
            .background(Theme.background.ignoresSafeArea())
            .navigationTitle("Export")
            .navigationBarTitleDisplayMode(.inline)
            // Block interactive swipe-dismiss while the archive is being built, matching the
            // disabled Done button. (finding #8.)
            .interactiveDismissDisabled(isWorking)
            // DIFF-22: the book's choices are this journey's, kept on this device, so making the book
            // again after more photographs arrive starts from where the family left it.
            .task {
                if let saved = BookOptionsStore.load(journeyID: journey.id) { book = saved }
                bookLoaded = true
            }
            .onChange(of: book) { _, options in
                if bookLoaded { BookOptionsStore.save(options, journeyID: journey.id) }
            }
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") { dismiss() }.tint(Theme.accentText)
                        .disabled(isWorking)
                }
            }
        }
    }

    private var isWorking: Bool {
        if case .working = phase { return true }
        if case .working = bookPhase { return true }
        return false
    }

    // MARK: - Photo book (DIFF-19)

    @ViewBuilder
    private var bookSection: some View {
        Section {
            Picker("Format", selection: $book.format.trim) {
                ForEach(BookFormat.Trim.allCases) { trim in
                    Text(trim.label).tag(trim)
                }
            }
            .disabled(isWorking)
            Toggle("Bleed (3 mm)", isOn: $book.format.bleed)
                .disabled(isWorking)
                .accessibilityHint("Adds 3 millimetres on every side for the print service to trim away")
            Toggle("Links to the journey", isOn: $book.includeLinks)
                .disabled(isWorking)
                .accessibilityHint("Prints a small QR code on the cover and on each day")
            NavigationLink {
                BookChoicesView(journey: journey, options: $book)
                    .environmentObject(store)
            } label: {
                Label("Story", systemImage: "text.book.closed")
            }
            .disabled(isWorking)
            Picker("Photos per day", selection: $book.maxPhotosPerDay) {
                ForEach(Self.photoCaps, id: \.self) { cap in
                    if let cap { Text("Up to \(cap)").tag(cap as Int?) } else { Text("All").tag(nil as Int?) }
                }
            }
            .disabled(isWorking)

            switch bookPhase {
            case .idle:
                Button {
                    Task { await runBook() }
                } label: {
                    Label("Create photo book", systemImage: "book.closed")
                }
                .disabled(isWorking)

            case .working(let fraction):
                VStack(alignment: .leading, spacing: 8) {
                    ProgressView(value: fraction)
                    Text("Making the book…")
                        .font(.caption)
                        .foregroundStyle(Theme.textSecondary)
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("Making the photo book")
                .accessibilityValue(Text("\(Int((fraction * 100).rounded())) percent"))

            case .done(let export):
                ShareLink(item: export.pdfURL) {
                    Label("Save or share the PDF", systemImage: "doc.richtext")
                }
                ShareLink(item: export.pagesArchiveURL) {
                    Label("Save or share the page images", systemImage: "photo.stack")
                }
                .accessibilityHint("A zip with one JPEG per page, for a photo-book service's editor")
                Text("\(export.pageCount) pages, 300 dpi")
                    .font(.caption)
                    .foregroundStyle(Theme.textSecondary)
                Button("Make another") { bookPhase = .idle }

            case .failed(let message):
                Text(message)
                    .font(.footnote)
                    .foregroundStyle(Theme.warning)
                Button("Try again") { bookPhase = .idle }
                    .accessibilityLabel("Try making the book again")
            }
        } header: {
            Text("Photo book")
        } footer: {
            VStack(alignment: .leading, spacing: 6) {
                Text("A PDF, and one image per page for photo-book services that build the book in their own editor. Every day carries its own map, profile, words and photos, so the book needs no phone. Your choices are kept, so you can make it again when more photos arrive.")
                if book.includeLinks {
                    Text("Each code opens the journey in Akashic for people who already have it — you, and family you share it with. Nothing is published.")
                }
                if book.format.bleed {
                    Text("Bleed adds 3 mm on every side for the printer to cut away. Turn it off for a PDF to read on screen.")
                }
            }
        }
    }

    private func runBook() async {
        bookPhase = .working(0)
        let grouped = store.photosByDay(forJourneyID: journey.id)
        let all = store.photos(forJourneyID: journey.id)
        let hero = all.first(where: \.isHero) ?? all.first(where: { !$0.isVideo })

        // Only the photographs the book will print are fetched: pagination decides, then the
        // originals for exactly those are streamed to the device (MAPPING §13).
        // Unassigned photographs (travel days without a camp) are part of the story too (DIFF-22).
        let pages = StoryPagination.pages(journey: journey, photosByDay: grouped.byDay,
                                          heroPhotoID: hero?.id, options: book, unassigned: grouped.unassigned)
        let needed = Set(StoryPagination.referencedPhotoIDs(pages))
        var byDay = grouped.byDay
        var unassigned = grouped.unassigned
        var heroPhoto = hero
        if let fetcher = store.mediaFetcher, !needed.isEmpty {
            await fetcher.prefetchOriginals(for: all.filter { needed.contains($0.id) })
            let refreshed = Dictionary(store.photos(forJourneyID: journey.id).map { ($0.id, $0) },
                                       uniquingKeysWith: { a, _ in a })
            byDay = byDay.mapValues { $0.map { refreshed[$0.id] ?? $0 } }
            unassigned = unassigned.map { refreshed[$0.id] ?? $0 }
            heroPhoto = hero.map { refreshed[$0.id] ?? $0 }
        }

        do {
            let workspace = try ExportWorkspace.make()
            let export = try await BookExporter.export(journey: journey, photosByDay: byDay,
                                                       heroPhoto: heroPhoto, options: book,
                                                       unassigned: unassigned,
                                                       into: workspace) { fraction in
                bookPhase = .working(fraction)
            }
            bookPhase = .done(export)
        } catch {
            bookPhase = .failed(error.localizedDescription)
        }
    }

    private func runExport() async {
        phase = .working(0)
        var photos = includePhotos ? store.photos(forJourneyID: journey.id) : []
        // v2: originals live on PhotoMedia records (excluded media zone), so an export must first
        // stream any that are not on this device (MAPPING §13). Best-effort — whatever still can't
        // be fetched stays in the honest `missingPhotos` list. Then re-read so the freshly stored
        // local paths are picked up.
        if includePhotos, let fetcher = store.mediaFetcher, !photos.isEmpty {
            await fetcher.prefetchOriginals(for: photos)
            photos = store.photos(forJourneyID: journey.id)
        }
        // Comments are stored per day; the export wants the whole journey's worth.
        let comments = journey.camps.flatMap { store.commentService.comments(forWaypoint: $0.id) }
        let journey = self.journey
        let includePhotos = self.includePhotos

        do {
            let result = try await Task.detached(priority: .userInitiated) { () throws -> JourneyExporter.Result in
                // Each export gets its own directory, so a rerun never mixes with the previous
                // archive and cleanup is a single removeItem.
                let workspace = try ExportWorkspace.make()
                var options = JourneyExporter.Options()
                options.includePhotos = includePhotos
                let exporter = JourneyExporter()
                let written = try exporter.writeExport(journey: journey,
                                                       photos: photos,
                                                       comments: comments,
                                                       into: workspace,
                                                       options: options)
                let zipped = try ExportArchive.zip(folder: written.fileURL)
                return JourneyExporter.Result(fileURL: zipped,
                                              photoCount: written.photoCount,
                                              missingPhotos: written.missingPhotos)
            }.value

            phase = .done(result.fileURL,
                          photoCount: result.photoCount,
                          missing: result.missingPhotos.count)
        } catch {
            phase = .failed(error.localizedDescription)
        }
    }
}

/// Scratch space for exports, under Caches so the system can reclaim it if storage runs short —
/// an export is a transient artifact, not something to back up or keep forever.
enum ExportWorkspace {
    static func make(fileManager: FileManager = .default) throws -> URL {
        let base = try fileManager.url(for: .cachesDirectory, in: .userDomainMask,
                                       appropriateFor: nil, create: true)
            .appendingPathComponent("Exports", isDirectory: true)
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        try fileManager.createDirectory(at: base, withIntermediateDirectories: true)
        return base
    }

    /// Drop every previous export. Called at launch: the files are only needed until the user
    /// has shared them, and a 5 GB archive left in Caches is a real cost on a phone.
    static func purge(fileManager: FileManager = .default) {
        guard let base = try? fileManager.url(for: .cachesDirectory, in: .userDomainMask,
                                              appropriateFor: nil, create: false)
            .appendingPathComponent("Exports", isDirectory: true) else { return }
        try? fileManager.removeItem(at: base)
    }
}
