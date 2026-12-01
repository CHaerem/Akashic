# Sample pages of the photo book (DIFF-19)

The demo Mount Kenya journey (`Fixtures/recovered/mountKenya.json`) rendered as a **square
30 × 30 cm book with 3 mm bleed and "Links to the journey" on**: five of its fourteen pages,
scaled down to 1200 px from the 3614 × 3614 px print images the export produces.

| File | Page |
|---|---|
| `square-01-cover.png` | Cover: hero photograph to the bleed, title, and the whole journey's QR code |
| `square-02-route-map.png` | The route, with the journey's elevation profile and where each day ended |
| `square-03-day-opening.png` | Day 1: a day with no leg of its own, so its map is a pin on the whole route |
| `square-10-day-opening-summit.png` | A day opening with its own leg, profile, notes, photos and day QR (left-hand page, so the code sits on the left) |
| `square-04-photo-page.png` | A continuation page of the day's photographs |

**None of these images is a photograph of the trek or of anyone.** The three landscapes are the
repository's generated demo art (`Fixtures/demo-media/`) and the flat ridge-line images are
painted by the test itself. Real family photographs are never committed.

Regenerate with:

```bash
cd apple && xcodegen generate && \
TEST_RUNNER_AKASHIC_BOOK_SAMPLES_DIR="$PWD/Docs/book" xcodebuild -project Akashic.xcodeproj \
  -scheme Akashic -configuration Debug \
  -destination "platform=iOS Simulator,name=$(xcrun simctl list devices available | grep -oE 'iPhone [0-9]+ Pro' | head -1)" \
  CODE_SIGNING_ALLOWED=NO -only-testing:AkashicTests/PrintBookSampleTests test
```

The maps are Apple Maps snapshots and need network access, so a run without it draws the
"no route" line instead of a map.
