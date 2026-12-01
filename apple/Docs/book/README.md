# Sample pages of the photo book (DIFF-19, DIFF-22)

The demo Mount Kenya journey (`Fixtures/recovered/mountKenya.json`) made into a **square
30 × 30 cm book with 3 mm bleed and "Links to the journey" on**. It renders in Norwegian (`nb-*`, the language of
the book being printed) and in English (`en-*`, only the pages where the text differs
meaningfully). The 26-page book is scaled down from 3614 × 3614 px print images; spreads are two facing pages in one
image.

| File | Page | What it shows |
|---|---|---|
| `nb-01-cover.png` | 1 | Hero photograph to the bleed, title, dates, the whole journey's QR code |
| `nb-02-opening-spread.png` | 2–3 | Opening spread: the whole route with each day's number, facing distance, highest point, days and the journey's own description |
| `nb-11-chapter-opening.png` | 11 | A chapter opens: one large photograph, the place, one sentence; the numbers small in the margin; the day's QR code |
| `nb-12-the-day.png` | 12 | The day itself: its map zoomed to that day's leg, its profile, the rest of its words |
| `nb-18-highlight-spread.png` | 18–19 | The one highlight spread: a full-bleed photograph with no text, facing the journey's profile with the summit marked |
| `nb-06-photo-page.png` | 6 | A photo page (a feature and a pair). Photo pages vary between one, two, three and four photographs |
| `nb-26-closing.png` | 26 | A calm photograph, a dedication, who was there, the totals |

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
