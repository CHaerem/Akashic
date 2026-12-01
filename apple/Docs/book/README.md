# Sample pages of the photo book (DIFF-19, DIFF-22)

The demo Mount Kenya journey (`Fixtures/recovered/mountKenya.json`) made into a **square
30 × 30 cm book with 3 mm bleed and "Links to the journey" on**. It renders in Norwegian (`nb-*`, the language of
the book being printed) and in English (`en-*`, only the pages where the text differs
meaningfully). The 28-page book is scaled down from 3614 × 3614 px print images; spreads are two facing pages in one
image.

| File | Page | What it shows |
|---|---|---|
| `nb-01-cover.png` | 1 | Hero photograph to the bleed, title, dates, the whole journey's QR code |
| `nb-02-opening-spread.png` | 2–3 | Opening spread: the whole route with each day's number, facing distance, highest point, **days counted from the dates (8, not the stored 4)** and the journey's own description |
| `nb-04-travel-day.png` | 4 | A day with no camp (the arrival day): its date as title and its photographs. Nothing is invented for it |
| `nb-12-chapter-opening.png` | 12 | A chapter opens: one large photograph, the place, one sentence; the numbers small in the margin; the day's QR code |
| `nb-13-the-day.png` | 13 | The day itself. Its route leg in the demo data is too coarse to print (4 points, 2.4 km against a recorded 7 km), so it shows a pin on the route instead |
| `nb-20-highlight-spread.png` | 20–21 | The one highlight spread: a full-bleed photograph with no text, facing the journey's profile with the summit marked |
| `nb-24-safari-chapter.png`, `nb-25-safari-day.png` | 24–25 | A day off the route (the safari): its own chapter, a regional map with the place pinned, no leg and no profile |
| `nb-07-photo-page.png` | 7 | A photo page (a feature and a pair). Photo pages vary between one, two, three and four photographs |
| `nb-28-closing.png` | 28 | A calm photograph, a dedication, who was there, the totals |

**The painted ridge lines are placeholders for photographs and exist only in these samples.** A
real book never prints a generic illustration: a chapter whose day has no photograph opens with
the words alone (a typographic page), and a travel day with no camp appears only if it has
photographs.

The dedication and the names are placeholders typed by the sample test, not the family's.

**None of these images is a photograph of the trek or of anyone.** The three landscapes are the
repository's generated demo art (`Fixtures/demo-media/`; the Kilimanjaro and Machu Picchu art
stand in for Kenya photographs) and the flat ridge-line images are painted by the test itself.
Real family photographs are never committed.

Regenerate (English, then Norwegian):

```bash
cd apple && xcodegen generate
DEST="platform=iOS Simulator,name=$(xcrun simctl list devices available | grep -oE 'iPhone [0-9]+ Pro' | head -1)"
TEST_RUNNER_AKASHIC_BOOK_SAMPLES_DIR="$PWD/Docs/book" xcodebuild -project Akashic.xcodeproj -scheme Akashic \
  -destination "$DEST" CODE_SIGNING_ALLOWED=NO -only-testing:AkashicTests/PrintBookSampleTests test
TEST_RUNNER_AKASHIC_BOOK_SAMPLES_DIR="$PWD/Docs/book" xcodebuild -project Akashic.xcodeproj -scheme Akashic \
  -destination "$DEST" CODE_SIGNING_ALLOWED=NO -testLanguage nb -testRegion NO \
  -only-testing:AkashicTests/PrintBookSampleTests test
```

The test writes singles at 1200 px and spreads at 1800 px; the committed copies were shrunk to
1000 and 1600 with `sips -Z` to keep the repository small. The maps are Apple Maps snapshots and
need network access. If a page shows "No route was recorded" instead of a map, MapKit in the
simulator has stalled (see CLAUDE.md); reboot the simulator and run again.
