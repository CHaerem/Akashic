import XCTest
@testable import Akashic

/// SHIP-07 — the parser that decides whether an incoming URL is a journey deep link.
///
/// This exists because the entitlement is only half the feature. `onOpenURL` was GPX-only, so adding
/// `associated-domains` on its own would have made a tapped showcase link open the app, fail to parse
/// as GPX, and show "Couldn't open this file" — a worse outcome than the link staying in Safari. These
/// tests pin the branch that prevents that.
final class UniversalLinkTests: XCTestCase {

    private func slug(_ string: String) -> String? {
        guard let url = URL(string: string) else { return nil }
        return AkashicApp.showcaseJourneySlug(from: url)
    }

    // MARK: - What must be recognised

    /// The exact shape `AppInfo.showcaseURL` builds. If this test and that function ever disagree, the
    /// share button produces links the app cannot open — which is the whole failure this guards.
    func testTheLinkTheAppItselfBuildsIsRecognised() throws {
        let url = try XCTUnwrap(AppInfo.showcaseURL(slug: "kilimanjaro"))
        XCTAssertEqual(AkashicApp.showcaseJourneySlug(from: url), "kilimanjaro",
                       "the app must be able to open the links it hands out")
    }

    func testApexAndWwwBothResolve() {
        XCTAssertEqual(slug("https://akashic.no/?journey=kilimanjaro"), "kilimanjaro")
        XCTAssertEqual(slug("https://www.akashic.no/?journey=kilimanjaro"), "kilimanjaro")
    }

    func testCaseInsensitiveHost() {
        XCTAssertEqual(slug("https://AKASHIC.NO/?journey=inca-trail"), "inca-trail")
    }

    /// Extra query parameters must not defeat the match — analytics or campaign tags get appended to
    /// shared links in the wild.
    func testOtherQueryParametersAreIgnored() {
        XCTAssertEqual(slug("https://akashic.no/?utm_source=sms&journey=mount-kenya&ref=x"), "mount-kenya")
    }

    /// A disambiguated published slug is what a cross-owner collision produces, and it is the value the
    /// link actually carries — see the note on `AppInfo.showcaseURL`.
    func testOwnerDisambiguatedSlugSurvives() {
        XCTAssertEqual(slug("https://akashic.no/?journey=kilimanjaro-2"), "kilimanjaro-2")
    }

    // MARK: - What must fall through to the GPX path

    /// **The security-relevant case.** Without the host check, any site could hand the app a
    /// `?journey=` link and steer what it opens.
    func testAnotherHostIsRefused() {
        XCTAssertNil(slug("https://evil.example.com/?journey=kilimanjaro"))
        XCTAssertNil(slug("https://akashic.no.evil.example.com/?journey=kilimanjaro"),
                     "a suffix attack on the host must not match")
    }

    func testAFileURLFallsThrough() {
        XCTAssertNil(slug("file:///var/mobile/Containers/Data/tmp/route.gpx"),
                     "a GPX import must still reach handleOpenedGPX")
    }

    func testTheBareSiteIsNotADeepLink() {
        XCTAssertNil(slug("https://akashic.no/"))
        XCTAssertNil(slug("https://akashic.no/privacy.html"))
    }

    /// An empty value returns nil on purpose: selecting nothing would look like the app ignored the
    /// tap, whereas falling through surfaces the existing error.
    func testAnEmptyJourneyValueIsNotADeepLink() {
        XCTAssertNil(slug("https://akashic.no/?journey="))
        XCTAssertNil(slug("https://akashic.no/?journey"))
    }

    /// The AASA pattern is `"?": {"journey": "?*"}`, so a path-addressed link is not something the
    /// system would route here — and if one arrives anyway it must not be treated as a deep link.
    func testPathAddressedLinksAreNotMatched() {
        XCTAssertNil(slug("https://akashic.no/journey/kilimanjaro"))
    }

    // MARK: - The entitlement itself

    /// The parser and the entitlement have to agree on the domain, and they live in different files —
    /// exactly the pair that drifts. This reads the shipped entitlement rather than trusting it.
    func testEveryEntitlementDeclaresTheApplinksDomain() throws {
        // The three configs that can run signed: Debug-CloudKit, Release-CloudKit, Production.
        for name in ["Akashic", "Akashic-Release", "Akashic-Production"] {
            let url = URL(fileURLWithPath: #filePath)
                .deletingLastPathComponent()          // AkashicTests/
                .deletingLastPathComponent()          // apple/
                .appendingPathComponent("Akashic/Support/\(name).entitlements")
            guard let data = try? Data(contentsOf: url) else {
                throw XCTSkip("entitlements not readable from the test bundle: \(name)")
            }
            let plist = try XCTUnwrap(
                try PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any])
            let domains = plist["com.apple.developer.associated-domains"] as? [String]
            XCTAssertEqual(domains, ["applinks:akashic.no"],
                           "\(name).entitlements must declare exactly the apex applinks domain")
        }
    }
}

/// DIFF-18 — the day deep link. This URL is printed on paper as a QR code, so these tests pin the
/// literal string rather than round-tripping through the builder alone: a round trip stays green if
/// the builder and the parser drift together, and a printed book cannot drift with them.
@MainActor
final class DayDeepLinkTests: XCTestCase {

    private func link(_ string: String) -> AppInfo.JourneyLink? {
        guard let url = URL(string: string) else { return nil }
        return AppInfo.JourneyLink(url: url)
    }

    // MARK: - The frozen format

    func testTheDayLinkIsExactlyThePrintedFormat() {
        XCTAssertEqual(AppInfo.journeyURL(slug: "mount-kenya", day: 3)?.absoluteString,
                       "https://akashic.no/?journey=mount-kenya&day=3")
    }

    func testAJourneyLinkWithoutADayIsTheShareLink() {
        XCTAssertEqual(AppInfo.journeyURL(slug: "mount-kenya", day: nil),
                       AppInfo.showcaseURL(slug: "mount-kenya"))
        XCTAssertEqual(AppInfo.journeyURL(slug: "mount-kenya", day: nil)?.absoluteString,
                       "https://akashic.no/?journey=mount-kenya")
    }

    func testTheBuiltDayLinkParsesBack() throws {
        let url = try XCTUnwrap(AppInfo.journeyURL(slug: "kilimanjaro-2", day: 12))
        XCTAssertEqual(AppInfo.JourneyLink(url: url), AppInfo.JourneyLink(slug: "kilimanjaro-2", day: 12))
    }

    // MARK: - Parsing

    func testALiteralPrintedLinkParses() {
        XCTAssertEqual(link("https://akashic.no/?journey=mount-kenya&day=3"),
                       AppInfo.JourneyLink(slug: "mount-kenya", day: 3))
    }

    func testParameterOrderDoesNotMatter() {
        XCTAssertEqual(link("https://akashic.no/?day=3&journey=mount-kenya"),
                       AppInfo.JourneyLink(slug: "mount-kenya", day: 3))
    }

    /// A broken day must not cost the journey — the overview is a far better landing than nothing.
    func testAMalformedDayKeepsTheJourney() {
        for raw in ["", "three", "-1", "3.5", "9999999999999999999999"] {
            XCTAssertEqual(link("https://akashic.no/?journey=mount-kenya&day=\(raw)"),
                           AppInfo.JourneyLink(slug: "mount-kenya", day: nil), "day=\(raw)")
        }
    }

    func testADayWithoutAJourneyIsNotALink() {
        XCTAssertNil(link("https://akashic.no/?day=3"))
    }

    func testTheDayIsIgnoredOnAnotherHost() {
        XCTAssertNil(link("https://evil.example.com/?journey=mount-kenya&day=3"))
    }

    func testTheSlugOnlyViewStillReadsADayLink() throws {
        let url = try XCTUnwrap(URL(string: "https://akashic.no/?journey=mount-kenya&day=3"))
        XCTAssertEqual(AkashicApp.showcaseJourneySlug(from: url), "mount-kenya")
    }

    // MARK: - Resolving the day on a journey

    private func journey(dayNumbers: [Int]) -> Journey {
        var journey = PhotoIngestTests.sampleJourney()
        journey.camps = dayNumbers.enumerated().map { index, day in
            var camp = journey.camps[0]
            camp.id = "camp-\(index)"
            camp.dayNumber = day
            return camp
        }
        return journey
    }

    /// A day is addressed by `dayNumber`, not position — the two diverge as soon as a journey starts
    /// at day 0 or skips a rest day, and the printed number is the one a reader sees.
    func testTheDayResolvesByDayNumberNotPosition() {
        XCTAssertEqual(journey(dayNumbers: [1, 2, 4, 5]).campIndex(forDayNumber: 4), 2)
        XCTAssertEqual(journey(dayNumbers: [0, 1, 2]).campIndex(forDayNumber: 1), 1)
    }

    func testTwoCampsOnOneDayResolveToTheFirst() {
        XCTAssertEqual(journey(dayNumbers: [1, 2, 2, 3]).campIndex(forDayNumber: 2), 1)
    }

    func testADayTheJourneyDoesNotHaveIsIgnored() {
        XCTAssertNil(journey(dayNumbers: [1, 2, 3]).campIndex(forDayNumber: 9))
    }
}
