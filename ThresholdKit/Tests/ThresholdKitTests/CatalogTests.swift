import Foundation
import Testing
@testable import ThresholdKit

private let today = Day(2026, 12, 31)

@Test func catalogIsWellFormed() {
    let presets = RuleCatalog.presets
    #expect((35...70).contains(presets.count))
    #expect(Set(presets.map(\.id)).count == presets.count)
    #expect(Set(presets.map(\.name)).count == presets.count)
    let known = Set(Locale.Region.isoRegions.map(\.identifier))
    for preset in presets {
        let rule = preset.template
        #expect(rule.presetID == preset.id)
        #expect(rule.name.isEmpty, "the app shows the localized name: \(preset.id)")
        #expect(preset.source.scheme == "https" && preset.source.host() != nil, "\(preset.id)")
        #expect(preset.checked <= today && preset.checked > Day(2026, 1, 1))
        #expect(preset.name.count > 3 && preset.name.count <= 50, "\(preset.id)")
        #expect(preset.summary.count > 40 && preset.summary.hasSuffix("."), "\(preset.id)")
        // The names go through String.LocalizationValue, where a percent sign starts a placeholder.
        #expect(!preset.name.contains("%") && !preset.summary.contains("%"))
        #expect(rule.countries.isEmpty == (preset.flagged == RuleCatalog.anywhere))
        #expect(Set(rule.countries).count == rule.countries.count)
        #expect(rule.countries.allSatisfy { known.contains($0.rawValue) }, "\(preset.id)")
        #expect(rule.alerts == rule.alerts.sorted(by: >) && rule.alerts.allSatisfy { $0 < rule.limit }, "\(preset.id)")
        #expect(!rule.isPinned)
        #expect(rule.limit > 0 && rule.limit < longest(rule.window), "\(preset.id)")
    }
}

/// The days that a window can hold.
private func longest(_ window: Rule.Window) -> Int {
    switch window {
    case .year, .substantialPresence: 366
    case .rolling(let days): days
    case .rollingMonths(let count): count * 31
    case .since: .max
    }
}

/// The host of a source is a government, a parliament, the EU or the OECD (whose residency notes are written by each tax authority).
@Test func sourcesAreOfficial() {
    let official = [
        "europa.eu", "gov.cy", "mfa.gov.tr", "planalto.gov.br", "indianvisaonline.gov.in", "service-public.gouv.fr", "fedlex.admin.ch", "gov.uk",
        "agenziaentrate.gov.it", "agenciatributaria.gob.es", "portaldasfinancas.gov.pt", "gesetze-im-internet.de", "bundesfinanzministerium.de",
        "legilux.public.lu", "belastingdienst.nl", "usp.gv.at", "ris.bka.gv.at", "revenue.ie", "skat.dk", "riksdagen.se", "lovdata.no", "vero.fi",
        "podatki.gov.pl", "aade.gr", "oecd.org", "matsne.gov.ge", "irs.gov", "canada.ca", "rd.go.th", "iras.gov.sg", "nta.go.jp", "ato.gov.au",
        "ird.govt.nz", "incometaxindia.gov.in", "mof.gov.ae", "legimonaco.mc",
    ]
    for preset in RuleCatalog.presets {
        let host = preset.source.host() ?? ""
        #expect(official.contains { host == $0 || host.hasSuffix("." + $0) }, "\(preset.id): \(host)")
    }
}

@Test func schengenHasItsMembersOf2026() {
    let codes = RuleCatalog.schengen.map(\.rawValue)
    #expect(codes.count == 29 && Set(codes).count == 29)
    for member in ["BG", "RO", "HR", "CH", "NO", "IS", "LI"] { #expect(codes.contains(member)) }
    for other in ["CY", "IE", "GB", "MC"] { #expect(!codes.contains(other)) }
    #expect(RuleCatalog.preset("schengen-90-180")?.template.countries == RuleCatalog.schengen)
}

/// With `.stayWithin`, the limit is the last day that is still fine. So the words of the law decide the number:
@Test func limitsFollowTheWordsOfTheLaw() {
    func limit(_ id: String) -> Int? { RuleCatalog.preset(id)?.template.limit }
    // "183 days or more", "at least 183 days", "more than half the year": the last fine day is one less.
    for id in ["generic-183", "france-183", "uk-183", "italy-183", "ireland-183", "us-substantial-presence", "canada-183", "singapore-183",
               "australia-183", "israel-183", "georgia-183"] { #expect(limit(id) == 182, "\(id)") }
    #expect(limit("switzerland-30") == 29)
    #expect(limit("switzerland-90") == 89)
    #expect(limit("ireland-280") == 279)
    #expect(limit("israel-425") == 424)
    #expect(limit("thailand-180") == 179)
    #expect(limit("india-182") == 181)
    #expect(limit("india-120") == 119)
    // "fewer than 16 days", "fewer than 46 days"; then ties count for more from day 91 and from day 121.
    #expect(limit("uk-15") == 15)
    #expect(limit("uk-45") == 45)
    #expect(limit("uk-90") == 90)
    #expect(limit("uk-120") == 120)
    // "more than 183 days": 183 is still fine.
    for id in ["spain-183", "portugal-183", "norway-183", "poland-183", "greece-183", "cyprus-183", "brazil-183", "new-zealand-183", "indonesia-183",
               "germany-work-183", "netherlands-work-183", "japan-work-183"] { #expect(limit(id) == 183, "\(id)") }
    #expect(limit("norway-270") == 270)
    #expect(limit("sweden-160") == 160)
    #expect(limit("austria-70") == 70)
    // "up to 90 days", "not exceeding 180 days".
    for id in ["schengen-90-180", "cyprus-90-180", "turkey-90-180"] { #expect(limit(id) == 90) }
    for id in ["denmark-180", "brazil-visitor-180", "india-evisa-180"] { #expect(limit(id) == 180) }
    // "more than six months": the shortest six months, from 1 January to 30 June, are 181 days. Austria says "after six months": one less.
    for id in ["germany-six-months", "luxembourg-six-months", "finland-six-months", "malta-six-months", "turkey-six-months"] { #expect(limit(id) == 181) }
    #expect(limit("austria-six-months") == 180)
    // Goals: the number to reach.
    for (id, days) in ["uae-183": 183, "uae-90": 90, "cyprus-60": 60, "monaco-183": 183, "canada-citizenship-1095": 1_095, "canada-pr-730": 730] {
        #expect(limit(id) == days)
        #expect(RuleCatalog.preset(id)?.template.goal == .reach)
    }
}

@Test func yearsAndNightsFollowTheLaw() {
    func rule(_ id: String) -> Rule? { RuleCatalog.preset(id)?.template }
    #expect(rule("uk-183")?.window == .year(startMonth: 4, startDay: 6))
    #expect(rule("australia-183")?.window == .year(startMonth: 7, startDay: 1))
    #expect(rule("india-182")?.window == .year(startMonth: 4, startDay: 1))
    // Midnight, a night slept there, or "the day of departure does not count".
    let midnight = Set(RuleCatalog.presets.filter { $0.template.counting == .midnight }.map(\.id))
    #expect(midnight == ["uk-183", "uk-120", "uk-90", "uk-45", "uk-15", "portugal-183", "sweden-160", "cyprus-183", "cyprus-60"])
}

@Test func genericRuleTakesACountry() {
    let rule = RuleCatalog.generic183(CountryCode("FR"))
    #expect(rule.countries == [CountryCode("FR")] && rule.presetID == "generic-183")
    #expect(rule.limit == RuleCatalog.preset("generic-183")?.template.limit)
    #expect(RuleCatalog.preset(nil) == nil && RuleCatalog.preset("nope") == nil)
}

/// Outside the repository (the tests in a container see the package only) there is nothing to compare with.
@Test func everyPresetHasAFrenchText() throws {
    let file = URL(filePath: #filePath).deletingLastPathComponent().appending(path: "../../../Strings/rules.json").standardizedFileURL
    guard let data = try? Data(contentsOf: file) else { return }
    let french = try JSONDecoder().decode([String: String].self, from: data)
    for preset in RuleCatalog.presets {
        #expect(french[preset.name]?.isEmpty == false, "\(preset.id)")
        #expect(french[preset.summary]?.isEmpty == false, "\(preset.id)")
    }
}
