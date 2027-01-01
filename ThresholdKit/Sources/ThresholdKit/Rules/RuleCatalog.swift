import Foundation

/// A rule the app knows, with its official source. The texts are English keys: the app localizes them (Strings/rules.json).
public struct RulePreset: Identifiable, Hashable, Sendable {
    public enum Kind: String, Sendable, CaseIterable { case tax, visa, residence }
    public var id: String
    public var kind: Kind
    /// The country or countries the preset is listed under.
    public var flagged: CountryCode
    public var name: String
    /// Two sentences at most: what the law counts, and what else it looks at besides days.
    public var summary: String
    public var source: URL
    /// The date on which the source was read.
    public var checked: Day
    public var template: Rule
    public init(id: String, kind: Kind, flagged: CountryCode, name: String, summary: String, source: URL, checked: Day, template: Rule) {
        self.id = id; self.kind = kind; self.flagged = flagged; self.name = name; self.summary = summary
        self.source = source; self.checked = checked; self.template = template
    }
}

public enum RuleCatalog {
    /// The countries of the Schengen area, with no border control between them: 25 of the European Union and four others.
    /// Cyprus and Ireland are not in it. Source: home-affairs.ec.europa.eu, "Schengen area", read on 2026-12-31.
    public static let schengen: [CountryCode] = [
        "AT", "BE", "BG", "CH", "CZ", "DE", "DK", "EE", "ES", "FI", "FR", "GR", "HR", "HU", "IS",
        "IT", "LI", "LT", "LU", "LV", "MT", "NL", "NO", "PL", "PT", "RO", "SE", "SI", "SK",
    ].map { CountryCode($0) }

    /// Listed under this code when a preset fits every country: "ZZ" is ISO 3166's "unknown". Its template has no country.
    public static let anywhere = CountryCode("ZZ")
    /// The flag of the presets of the whole Schengen area.
    public static let europe = CountryCode("EU")

    /// `limit` is the last number of days that stays within the law: "resident from 183 days" is 182, "more than 183 days" is 183.
    /// For a goal it is the number to reach. CatalogTests says which law uses which words.
    public static let presets: [RulePreset] = [
        RulePreset(id: "generic-183", kind: .tax, flagged: anywhere, name: "183 days in the year",
                   summary: "Many countries see you as a tax resident when you spend more than half of the year there. Each law counts in its own way, so check the one of your country.",
                   source: URL(string: "https://europa.eu/youreurope/citizens/work/taxes/income-taxes-abroad/index_en.htm")!, checked: checked, template: generic(countries: [])),
        // MARK: Visits
        preset("schengen-90-180", .visa, "EU", .rolling(days: 180), 90, countries: schengen,
               "Schengen, 90 days in 180",
               "A visitor may stay 90 days in any period of 180 days, all Schengen countries together. The days of arrival and departure both count.",
               "https://home-affairs.ec.europa.eu/policies/schengen/schengen-visas/short-stay-calculator_en"),
        preset("cyprus-90-180", .visa, "CY", .rolling(days: 180), 90,
               "Cyprus, 90 days in 180",
               "A visitor may stay 90 days in any period of 180 days. Cyprus is not in the Schengen area yet, so its days are counted apart.",
               "https://www.gov.cy/en/information/visas/"),
        preset("turkey-90-180", .visa, "TR", .rolling(days: 180), 90,
               "Türkiye, 90 days in 180",
               "Many passports allow 90 days without a visa in any period of 180 days. The limit depends on your nationality, so check the line of your country.",
               "https://www.mfa.gov.tr/visa-information-for-foreigners.en.mfa"),
        preset("brazil-visitor-180", .visa, "BR", .rollingMonths(count: 12), 180,
               "Brazil, 180 days for visitors",
               "A visit lasts 90 days, and the police may extend it, up to 180 days in a year. The law counts that year from your first entry; Threshold counts the last 12 months, which is stricter.",
               "https://www.planalto.gov.br/ccivil_03/_ato2015-2018/2017/decreto/d9199.htm"),
        preset("india-evisa-180", .visa, "IN", .year(startMonth: 1, startDay: 1), 180,
               "India, 180 days on an e-visa",
               "With a tourist e-visa of one or five years, you may spend 180 days in India in a calendar year. Other visas have other limits.",
               "https://indianvisaonline.gov.in/evisa/tvoa.html"),
        // MARK: Tax residence: Europe
        preset("france-183", .tax, "FR", .year(startMonth: 1, startDay: 1), 182,
               "France, 183 days",
               "Your home comes first, then your main place of stay: 183 days in the year is only the usual sign of it (article 4 B of the tax code). Your main work or your main economic interests in France are enough too.",
               "https://www.service-public.gouv.fr/particuliers/vosdroits/F62?lang=en"),
        preset("switzerland-30", .tax, "CH", .rolling(days: 60), 29,
               "Switzerland, 30 days with work",
               "A stay of 30 days with paid work makes you a tax resident, and short absences do not stop the count. The law looks at one stay; Threshold counts your days in the last 60, which is close but not the same.",
               "https://www.fedlex.admin.ch/filestore/fedlex.data.admin.ch/eli/cc/1991/1184_1184_1184/20260101/fr/html/fedlex-data-admin-ch-eli-cc-1991-1184_1184_1184-20260101-fr-html.html"),
        preset("switzerland-90", .tax, "CH", .rolling(days: 180), 89,
               "Switzerland, 90 days without work",
               "A stay of 90 days without paid work makes you a tax resident, and short absences do not stop the count. The law looks at one stay; Threshold counts your days in the last 180, which is close but not the same.",
               "https://www.fedlex.admin.ch/filestore/fedlex.data.admin.ch/eli/cc/1991/1184_1184_1184/20260101/fr/html/fedlex-data-admin-ch-eli-cc-1991-1184_1184_1184-20260101-fr-html.html"),
        preset("uk-183", .tax, "GB", .year(startMonth: 4, startDay: 6), 182, counting: .midnight,
               "United Kingdom, 183 days",
               "With 183 days in the tax year, which starts on 6 April, you are resident whatever else is true. A day counts when you are there at midnight.",
               "https://www.gov.uk/government/publications/rdr3-statutory-residence-test-srt/guidance-note-for-statutory-residence-test-srt-rdr3"),
        preset("uk-120", .tax, "GB", .year(startMonth: 4, startDay: 6), 120, counting: .midnight,
               "United Kingdom, 120 days",
               "Over 120 days in the tax year, a single tie makes you resident if you were resident in one of the last three years. If you were not, it takes two ties.",
               "https://www.gov.uk/government/publications/rdr3-statutory-residence-test-srt/guidance-note-for-statutory-residence-test-srt-rdr3"),
        preset("uk-90", .tax, "GB", .year(startMonth: 4, startDay: 6), 90, counting: .midnight,
               "United Kingdom, 90 days",
               "From 91 days in the tax year, two ties make you resident if you were resident in one of the last three years. If you were not, it takes three ties.",
               "https://www.gov.uk/government/publications/rdr3-statutory-residence-test-srt/guidance-note-for-statutory-residence-test-srt-rdr3"),
        preset("uk-45", .tax, "GB", .year(startMonth: 4, startDay: 6), 45, counting: .midnight,
               "United Kingdom, 45 days",
               "With fewer than 46 days in the tax year, you are not resident if you were not in any of the last three years. From 46, your ties count.",
               "https://www.gov.uk/government/publications/rdr3-statutory-residence-test-srt/guidance-note-for-statutory-residence-test-srt-rdr3"),
        preset("uk-15", .tax, "GB", .year(startMonth: 4, startDay: 6), 15, counting: .midnight,
               "United Kingdom, 15 days",
               "With fewer than 16 days in the tax year, you are not resident, even if you were in one of the last three years. From 16, your ties count.",
               "https://www.gov.uk/government/publications/rdr3-statutory-residence-test-srt/guidance-note-for-statutory-residence-test-srt-rdr3"),
        preset("italy-183", .tax, "IT", .year(startMonth: 1, startDay: 1), 182,
               "Italy, 183 days",
               "Since 2024, being in Italy for most of the year is enough, and a part of a day counts as a day. A home, close family ties or the population register can be enough too.",
               "https://www.agenziaentrate.gov.it/portale/web/english/residence-for-tax-purposes"),
        preset("spain-183", .tax, "ES", .year(startMonth: 1, startDay: 1), 183,
               "Spain, 183 days",
               "You are resident with more than 183 days in the calendar year, and occasional trips abroad count as days in Spain. The centre of your economic interests in Spain is enough too.",
               "https://sede.agenciatributaria.gob.es/Sede/no-residentes/residencia-personas-fisicas-juridicas/persona-fisica-residente-espana.html"),
        preset("portugal-183", .tax, "PT", .rollingMonths(count: 12), 183, counting: .midnight,
               "Portugal, 183 days in 12 months",
               "You are resident with more than 183 days in any 12 months, and a day counts when you sleep there. A home that you mean to live in is enough with fewer days.",
               "https://info.portaldasfinancas.gov.pt/pt/informacao_fiscal/codigos_tributarios/cirs_rep/Pages/irs16.aspx"),
        preset("germany-six-months", .tax, "DE", .rollingMonths(count: 12), 181,
               "Germany, six months",
               "One stay of more than six months makes you resident from its first day, and short breaks do not stop it. Threshold counts your days in the last 12 months, which is stricter; a home in Germany is enough without any count.",
               "https://www.gesetze-im-internet.de/ao_1977/__9.html"),
        preset("germany-work-183", .tax, "DE", .rollingMonths(count: 12), 183,
               "Germany, 183 days for work",
               "If you live abroad and work in Germany for a foreign employer, most tax treaties leave your pay untaxed there up to 183 days. Some treaties count a calendar year instead of 12 months.",
               "https://www.bundesfinanzministerium.de/Content/DE/Downloads/BMF_Schreiben/Internationales_Steuerrecht/Allgemeine_Informationen/2023-12-12-steuerliche-behandlung-arbeitslohn-doppelbesteuerungsabkommen.pdf?__blob=publicationFile&v=4"),
        preset("luxembourg-six-months", .tax, "LU", .rollingMonths(count: 12), 181,
               "Luxembourg, six months",
               "A stay of more than six months makes you resident from its first day. Threshold counts your days in the last 12 months, which is stricter; a home in Luxembourg is enough without any count.",
               "https://legilux.public.lu/filestore/eli/etat/leg/loi/1934/10/16/n2/jo/fr/html/eli-etat-leg-loi-1934-10-16-n2-jo-fr-html.html"),
        preset("netherlands-work-183", .tax, "NL", .rollingMonths(count: 12), 183,
               "Netherlands, 183 days for work",
               "If you live abroad and work there for a foreign employer, most tax treaties leave your pay untaxed up to 183 days. Residence itself has no day count: your home, your family and your work decide.",
               "https://www.belastingdienst.nl/wps/wcm/connect/bldcontenten/belastingdienst/business/payroll_taxes/you_are_not_established_in_the_netherlands_are_you_required_to_withhold_payroll_taxes/when_must_you_withhold_payroll_taxes1/tax_conventions"),
        preset("austria-six-months", .tax, "AT", .rollingMonths(count: 12), 180,
               "Austria, six months",
               "After a stay of six months you are taxed as a resident from its first day. Threshold counts your days in the last 12 months, which is stricter; a home in Austria is usually enough by itself.",
               "https://www.usp.gv.at/en/themen/steuern-finanzen/einkommensteuer-ueberblick/einkommensteuerpflicht.html"),
        preset("austria-70", .tax, "AT", .year(startMonth: 1, startDay: 1), 70,
               "Austria, 70 days in a second home",
               "A second home does not make you resident if you use it 70 days a year at most, and your life has been centred abroad for more than five years. You must keep a list of the days; Threshold counts every day in Austria, even away from that home.",
               "https://www.ris.bka.gv.at/Dokumente/Bundesnormen/NOR40046388/NOR40046388.html"),
        preset("ireland-183", .tax, "IE", .year(startMonth: 1, startDay: 1), 182,
               "Ireland, 183 days",
               "You are resident with 183 days in the calendar year. Any part of a day counts.",
               "https://www.revenue.ie/en/tax-professionals/documents/notes-for-guidance/tca/part34.pdf"),
        preset("ireland-280", .tax, "IE", .rollingMonths(count: 24), 279,
               "Ireland, 280 days in two years",
               "You are also resident with 280 days over this calendar year and the last one, but a year with 30 days or fewer is left out. Threshold counts the last 24 months, which is stricter before December.",
               "https://www.revenue.ie/en/tax-professionals/documents/notes-for-guidance/tca/part34.pdf"),
        preset("denmark-180", .tax, "DK", .rollingMonths(count: 12), 180,
               "Denmark, 180 days with a home",
               "If you own a home there, you may spend 180 days in any 12 months, and at most three months in a row, without becoming resident. The stay must be a holiday, without any work.",
               "https://skat.dk/en-us/individuals/taxation-in-denmark/tax-liability"),
        preset("sweden-160", .tax, "SE", .year(startMonth: 1, startDay: 1), 160, counting: .midnight,
               "Sweden, 160 days",
               "From 1 January 2027, more than 160 nights in a calendar year make you resident, or more than 120 when the year before was over 120 too. Until then, a stay of six months did.",
               "https://www.riksdagen.se/sv/dokument-och-lagar/dokument/svensk-forfattningssamling/inkomstskattelag-19991229_sfs-1999-1229/"),
        preset("norway-183", .tax, "NO", .rollingMonths(count: 12), 183,
               "Norway, 183 days in 12 months",
               "You are resident with more than 183 days in any 12 months. The days do not have to follow each other.",
               "https://lovdata.no/dokument/NL/lov/1999-03-26-14/KAPITTEL_2"),
        preset("norway-270", .tax, "NO", .rollingMonths(count: 36), 270,
               "Norway, 270 days in 36 months",
               "You are also resident with more than 270 days in any 36 months. Visits of 91 days a year are enough.",
               "https://lovdata.no/dokument/NL/lov/1999-03-26-14/KAPITTEL_2"),
        preset("finland-six-months", .tax, "FI", .rollingMonths(count: 12), 181,
               "Finland, six months",
               "A stay of more than six months makes your income from every country taxable in Finland. Threshold counts your days in the last 12 months, which is stricter than one stay.",
               "https://www.vero.fi/en/individuals/tax-cards-and-tax-returns/arriving_in_finland/"),
        preset("poland-183", .tax, "PL", .year(startMonth: 1, startDay: 1), 183,
               "Poland, 183 days",
               "You are resident with more than 183 days in the calendar year. The centre of your personal or economic interests in Poland is enough too.",
               "https://podatki.gov.pl/en/tax-residence"),
        preset("greece-183", .tax, "GR", .rollingMonths(count: 12), 183,
               "Greece, 183 days in 12 months",
               "You are resident with more than 183 days in any 12 months, from your first day there. A stay only for tourism or health may last up to 365 days.",
               "https://www.aade.gr/en/greeks-abroad-non-residents/income-taxation/tax-residence-natural-persons-itc"),
        preset("cyprus-183", .tax, "CY", .year(startMonth: 1, startDay: 1), 183, counting: .midnight,
               "Cyprus, 183 days",
               "You are resident with more than 183 days in the calendar year. The day you arrive counts, and the day you leave does not.",
               "https://www.gov.cy/mof-tax/en/documents/tax-residency-domicility/"),
        preset("malta-six-months", .tax, "MT", .year(startMonth: 1, startDay: 1), 181,
               "Malta, six months",
               "With more than six months in a calendar year, you are likely to be a tax resident. Your home, your ties and how often you come count as well.",
               "https://www.oecd.org/content/dam/oecd/en/topics/policy-issue-focus/aeoi/malta-residency.pdf"),
        preset("turkey-six-months", .tax, "TR", .year(startMonth: 1, startDay: 1), 181,
               "Türkiye, six months",
               "A continuous stay of more than six months in a calendar year makes you resident, and short absences do not stop it. Threshold counts every day of the year, which is stricter.",
               "https://www.oecd.org/content/dam/oecd/en/topics/policy-issue-focus/aeoi/turkiye-tax-residency.pdf"),
        preset("georgia-183", .tax, "GE", .rollingMonths(count: 12), 182,
               "Georgia, 183 days in 12 months",
               "You are resident for the whole year with 183 days in any 12 months that end in that year. The days do not have to follow each other.",
               "https://matsne.gov.ge/en/document/view/1043717"),
        // MARK: Tax residence: the rest of the world
        preset("us-substantial-presence", .tax, "US", .substantialPresence, 182,
               "United States, substantial presence",
               "You are taxed as a resident from 183 weighted days: all of this year's, a third of last year's and a sixth of the year before. It also takes 31 days this year, and closer ties to another country can be an exception.",
               "https://www.irs.gov/individuals/international-taxpayers/substantial-presence-test"),
        preset("canada-183", .tax, "CA", .year(startMonth: 1, startDay: 1), 182,
               "Canada, 183 days",
               "With 183 days in the calendar year you are treated as a resident, unless a tax treaty says otherwise. A home or close family in Canada can be enough with fewer days.",
               "https://www.canada.ca/en/revenue-agency/services/tax/international-non-residents/individuals-leaving-entering-canada-non-residents/deemed-residents.html"),
        preset("brazil-183", .tax, "BR", .rollingMonths(count: 12), 183,
               "Brazil, 183 days in 12 months",
               "With a temporary visa or no visa, you are resident with more than 183 days in 12 months. With a permanent visa or a local job, you are resident on arrival.",
               "https://www.planalto.gov.br/ccivil_03/leis/l9718.htm"),
        preset("thailand-180", .tax, "TH", .year(startMonth: 1, startDay: 1), 179,
               "Thailand, 180 days",
               "You are resident with 180 days in the calendar year. Money that you earn abroad and bring into Thailand can then be taxed.",
               "https://www.rd.go.th/english/37749.html"),
        preset("singapore-183", .tax, "SG", .year(startMonth: 1, startDay: 1), 182,
               "Singapore, 183 days",
               "You are resident with 183 days of stay or work in the calendar year. Work that runs over two years can count as one period.",
               "https://www.iras.gov.sg/taxes/individual-income-tax/basics-of-individual-income-tax/tax-residency-and-tax-rates/working-out-my-tax-residency"),
        preset("japan-work-183", .tax, "JP", .rollingMonths(count: 12), 183,
               "Japan, 183 days for work",
               "If you live abroad and a foreign employer pays you, many tax treaties leave your pay untaxed up to 183 days. Residence itself comes with a home in Japan or one year of living there.",
               "https://www.nta.go.jp/english/taxes/individual/12006.htm"),
        preset("australia-183", .tax, "AU", .year(startMonth: 7, startDay: 1), 182,
               "Australia, 183 days",
               "You are resident with more than half of the income year in Australia, which starts on 1 July. It does not apply if your usual home is abroad and you do not mean to settle.",
               "https://www.ato.gov.au/individuals-and-families/coming-to-australia-or-going-overseas/residency-tests/residency-the-183-day-test"),
        preset("new-zealand-183", .tax, "NZ", .rollingMonths(count: 12), 183,
               "New Zealand, 183 days in 12 months",
               "You are resident with more than 183 days in any 12 months, and a part of a day counts. A permanent place to live there is enough with fewer days.",
               "https://www.ird.govt.nz/international-tax/individuals/tax-residency-status-for-individuals"),
        preset("india-182", .tax, "IN", .year(startMonth: 4, startDay: 1), 181,
               "India, 182 days",
               "You are resident with 182 days in the tax year, which starts on 1 April. With 60 days, you can be resident too if you spent 365 days there in the last four years.",
               "https://www.incometaxindia.gov.in/w/residential-status"),
        preset("india-120", .tax, "IN", .year(startMonth: 4, startDay: 1), 119,
               "India, 120 days for citizens abroad",
               "For an Indian citizen or a person of Indian origin on a visit, with an income in India over 15 lakh rupees, the mark is 120 days. It also takes 365 days in the last four years.",
               "https://www.incometaxindia.gov.in/w/residential-status"),
        preset("israel-183", .tax, "IL", .year(startMonth: 1, startDay: 1), 182,
               "Israel, 183 days",
               "With 183 days in the calendar year, the centre of your life is presumed to be in Israel. You or the tax office can prove otherwise, and a part of a day counts.",
               "https://www.oecd.org/content/dam/oecd/en/topics/policy-issue-focus/aeoi/israel-residency.pdf"),
        preset("israel-425", .tax, "IL", .rollingMonths(count: 36), 424,
               "Israel, 425 days in three years",
               "The same is presumed with 425 days over this year and the two before, when at least 30 are in this year. Threshold counts the last 36 months, which is stricter before December.",
               "https://www.oecd.org/content/dam/oecd/en/topics/policy-issue-focus/aeoi/israel-residency.pdf"),
        preset("indonesia-183", .tax, "ID", .rollingMonths(count: 12), 183,
               "Indonesia, 183 days in 12 months",
               "You are resident with more than 183 days in 12 months, from your first day there. Meaning to live in Indonesia is enough with fewer days.",
               "https://www.oecd.org/content/dam/oecd/en/topics/policy-issue-focus/aeoi/indonesia-residency.pdf"),
        // MARK: Residence and citizenship: days to reach
        preset("uae-183", .residence, "AE", .rollingMonths(count: 12), 183, goal: .reach,
               "United Arab Emirates, 183 days",
               "With 183 days in 12 months, you can be a tax resident of the Emirates. Any part of a day counts, and the days do not have to follow each other.",
               "https://mof.gov.ae/wp-content/uploads/2023/03/Ministerial-Decision-27-of-2023-of-Tax-Residency.pdf"),
        preset("uae-90", .residence, "AE", .rollingMonths(count: 12), 90, goal: .reach,
               "United Arab Emirates, 90 days",
               "With 90 days in 12 months, you can be a tax resident if you also meet other conditions, such as a permanent home or a job there. Check them with the tax authority before you rely on it.",
               "https://mof.gov.ae/wp-content/uploads/2023/03/Ministerial-Decision-27-of-2023-of-Tax-Residency.pdf"),
        preset("cyprus-60", .residence, "CY", .year(startMonth: 1, startDay: 1), 60, goal: .reach, counting: .midnight,
               "Cyprus, 60 days",
               "You can be a tax resident with 60 days in the calendar year, a home and work in Cyprus. You must also spend no more than 183 days in any other country.",
               "https://www.gov.cy/mof-tax/en/documents/tax-residency-domicility/"),
        preset("monaco-183", .residence, "MC", .year(startMonth: 1, startDay: 1), 183, goal: .reach,
               "Monaco, 183 days",
               "The residence certificate for tax asks for at least 183 days a year in Monaco. With fewer days, you must have spent more time there than in any other country.",
               "https://legimonaco.mc/tnc/ordonnance/1986/03-28-8.566/"),
        preset("canada-citizenship-1095", .residence, "CA", .rollingMonths(count: 60), 1095, goal: .reach,
               "Canada, 1,095 days for citizenship",
               "You need 1,095 days in Canada in the five years before you apply. Days before permanent residence count for half, so your official number may be lower than this one.",
               "https://www.canada.ca/en/immigration-refugees-citizenship/services/canadian-citizenship/adult-minor/who/check-adult-eligibility.html"),
        preset("canada-pr-730", .residence, "CA", .rollingMonths(count: 60), 730, goal: .reach,
               "Canada, 730 days for permanent residents",
               "To keep your status, you need 730 days in Canada in the last five years. Some of your days abroad can count too.",
               "https://www.canada.ca/en/immigration-refugees-citizenship/services/permanent-residents/status.html"),
    ]
    public static func preset(_ id: String?) -> RulePreset? { presets.first { $0.id == id } }
    /// The plain 183-day calendar-year rule for any country. It uses the stricter reading: resident from 183 days.
    public static func generic183(_ country: CountryCode) -> Rule { generic(countries: [country]) }

    private static func generic(countries: [CountryCode]) -> Rule {
        Rule(presetID: "generic-183", countries: countries, window: .year(startMonth: 1, startDay: 1), limit: 182)
    }
    private static let checked = Day(2026, 12, 31)

    private static func preset(_ id: String, _ kind: RulePreset.Kind, _ country: String, _ window: Rule.Window, _ limit: Int,
                               countries: [CountryCode]? = nil, goal: Rule.Goal = .stayWithin, counting: Rule.Counting = .anyPart,
                               _ name: String, _ summary: String, _ source: String) -> RulePreset {
        // A first alert at 30 days would sound at once on a limit of 29.
        let alerts = limit <= 50 ? [7, 3, 0] : limit <= 100 ? [15, 7, 0] : [30, 7, 0]
        let flagged = CountryCode(country)
        return RulePreset(id: id, kind: kind, flagged: flagged, name: name, summary: summary, source: URL(string: source)!, checked: checked,
                          template: Rule(presetID: id, countries: countries ?? [flagged], window: window, limit: limit, goal: goal,
                                         counting: counting, alerts: alerts))
    }
}
