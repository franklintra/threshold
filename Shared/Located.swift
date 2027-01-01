import Foundation
import ThresholdKit

extension CountryCode {
    /// "in Switzerland", "in the United States"; "en Suisse", "au Royaume-Uni", "aux États-Unis", "à Singapour".
    /// French chooses the preposition by the country's gender and number, so no single format string can hold it.
    var located: String {
        let name = localizedName, code = rawValue
        if Bundle.main.preferredLocalizations.first?.hasPrefix("fr") == true {
            switch code {
            case "XZ": return "en eaux internationales"
            case "VA": return "au Vatican"
            case "HK": return "à Hong Kong"
            case "MO": return "à Macao"
            case "BB", "DM", "GD": return "à la \(name)"
            case "PS", "TF": return "dans les \(name)"
            case "IO": return "dans le \(name)"
            case "BV", "CX", "IM", "NF": return "à l’\(name)"
            default: break
            }
            if Self.frenchTowns.contains(code) { return "à \(name)" }
            if Self.frenchPlurals.contains(code) { return "aux \(name)" }
            if Self.frenchFeminine.contains(code) { return "en \(name)" }
            if Self.frenchMasculine.contains(code) { return "au \(name)" }
            let plain = name.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "fr"))
            return "aeiou".contains(plain.first ?? "x") || plain.hasSuffix("e") ? "en \(name)" : "au \(name)"
        }
        return Self.englishArticle.contains(code) && !name.lowercased().hasPrefix("the ") ? "in the \(name)" : code == "XZ" ? "in international waters" : "in \(name)"
    }
    private static let englishArticle: Set = ["US", "GB", "NL", "AE", "PH", "BS", "GM", "MV", "DO", "CF", "KM", "KY", "FK", "FO", "CK", "MH", "SB", "TC", "VG", "VI",
                                              "UM", "MP", "CC", "GS", "AX", "PS", "BQ", "TF", "IO", "PN", "IM", "HM"]
    /// Islands and cities that take no article.
    private static let frenchTowns: Set = ["CU", "MT", "CY", "SG", "MC", "MG", "MU", "BH", "DJ", "TW", "PR", "OM", "RE", "YT", "GI", "TT", "LC", "KN", "VC",
                                           "AG", "GU", "AW", "CW", "SX", "MF", "BL", "PM", "NR", "NU", "ST", "SM", "KI", "TV", "WF", "SH", "GG", "JE", "AI", "MS", "TK"]
    private static let frenchPlurals: Set = ["US", "NL", "AE", "PH", "SC", "KM", "MV", "FJ", "BS", "MH", "SB", "KY", "FK", "FO", "CK", "TC", "VG", "VI", "AX", "MP", "UM",
                                             "CC", "BM", "AS", "BQ", "PW", "TO", "WS", "HM", "PN"]
    /// Feminine names that do not end with an e.
    private static let frenchFeminine: Set = ["KP", "KR", "MK", "GW", "HT", "GS"]
    /// Masculine names that end with an e.
    private static let frenchMasculine: Set = ["BZ", "CG", "KH", "MX", "MZ", "ZW", "SR"]
}
