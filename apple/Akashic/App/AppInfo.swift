import Foundation

/// Consumer-facing app metadata and legal/support links, kept in one place so the Settings
/// screen and (later) the paywall/onboarding never hard-code a URL or a version string.
enum AppInfo {

    // MARK: - External links
    //
    // One constants spot for the public pages. The site is a plain static host
    // (`https://akashic.no/...`); these pages must exist before the consumer build ships.

    static let privacyURL = URL(string: "https://akashic.no/privacy.html")!
    static let termsURL = URL(string: "https://akashic.no/terms.html")!
    static let supportURL = URL(string: "https://akashic.no/support.html")!

    /// The public showcase page for a published journey.
    ///
    /// `?journey=<slug>` is already the form the web client reads (`useTrekData.parseJourneyLink`)
    /// and the form declared in `public/.well-known/apple-app-site-association`, so this one URL
    /// serves both jobs: a page for anyone with the link, and — once the associated-domains
    /// entitlement lands (SHIP-07) — a Universal Link that opens the journey in the app instead.
    ///
    /// **Pass the slug the mirror was published under**, i.e. `PublicMirrorReport.publishedSlug`,
    /// never `journey.slug`. A cross-owner collision publishes to an owner-scoped variant while the
    /// local journey keeps its pretty slug, so building this from the domain object produces a link
    /// that 404s in exactly the case the disambiguation exists for.
    static func showcaseURL(slug: String) -> URL? {
        journeyURL(slug: slug, day: nil)
    }

    /// The canonical link to a journey, or to one day of it: `https://akashic.no/?journey=<slug>&day=<n>`.
    ///
    /// **This format is printed on paper** (DIFF-19's QR codes) and so must keep resolving for as long
    /// as a printed book exists. Treat it as a public, frozen contract: `journey` first, `day` second,
    /// `day` being the camp's `dayNumber` (not an array index), and nothing else in the query. The web
    /// client (`useTrekData.parseJourneyLink`) and `JourneyLink.init?(url:)` below both read exactly this
    /// shape, and `UniversalLinkTests` / `useTrekData.test.ts` pin the literal strings on both sides.
    ///
    /// The link carries no access of its own: a private journey's link is the same URL and opens only
    /// for someone who already has the journey (its owner or an iCloud share participant).
    static func journeyURL(slug: String, day: Int?) -> URL? {
        var components = URLComponents(string: "https://akashic.no/")
        var items = [URLQueryItem(name: "journey", value: slug)]
        if let day { items.append(URLQueryItem(name: "day", value: String(day))) }
        components?.queryItems = items
        return components?.url
    }

    /// A parsed journey link — the inverse of `journeyURL(slug:day:)`. (SHIP-07, DIFF-18)
    ///
    /// Deliberately strict about the host, so a `?journey=` on some other domain cannot steer the app,
    /// and lenient about `day`: a missing, non-numeric or negative `day` drops the day and keeps the
    /// journey, because opening the right journey on its overview beats refusing a link that was
    /// printed in a book years ago.
    struct JourneyLink: Equatable, Sendable {
        let slug: String
        let day: Int?

        init(slug: String, day: Int?) {
            self.slug = slug
            self.day = day
        }

        /// nil for anything that is not an Akashic journey link. `www` is accepted even though
        /// `applinks` declares the apex only: a link that reaches the app has already been admitted by
        /// the system, and being lenient costs nothing.
        init?(url: URL) {
            guard let components = URLComponents(url: url, resolvingAgainstBaseURL: false),
                  let host = components.host?.lowercased(),
                  host == "akashic.no" || host == "www.akashic.no",
                  let slug = components.queryItems?.first(where: { $0.name == "journey" })?.value,
                  !slug.isEmpty
            else { return nil }
            self.slug = slug
            let rawDay = components.queryItems?.first(where: { $0.name == "day" })?.value
            if let rawDay, let day = Int(rawDay), day >= 0 {
                self.day = day
            } else {
                self.day = nil
            }
        }
    }

    // MARK: - Version

    /// Marketing version, e.g. "0.1.0" (from `CFBundleShortVersionString`).
    static var marketingVersion: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "—"
    }

    /// Build number, e.g. "3" (from `CFBundleVersion`).
    static var buildNumber: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "—"
    }

    /// "0.1.0 (3)" — the one-line version shown on the Settings version row (which also doubles
    /// as the hidden developer-tools unlock target; see `DeveloperTools`).
    static var versionDisplay: String {
        "\(marketingVersion) (\(buildNumber))"
    }

    /// The `User-Agent` sent on Wikipedia/Wikivoyage API requests (see `KnowledgeRetrieval`).
    /// Wikimedia's REST API policy asks clients to identify themselves with an app name, version,
    /// and a contact URL so operators can reach out about traffic — this is that string, e.g.
    /// `"Akashic/0.1.0 (akashic.no; support@akashic.no)"`.
    static var wikimediaUserAgent: String {
        "Akashic/\(marketingVersion) (akashic.no; support@akashic.no)"
    }
}
