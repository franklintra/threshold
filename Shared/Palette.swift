import SwiftUI
import ThresholdKit

/// The colours of the app. Colour belongs to the countries; everything else is ink on ground.
enum Palette {
    static let ground = Color(light: 0xF6F5F1, dark: 0x101113)
    /// A raised surface: a sheet row, a card, a widget.
    static let surface = Color(light: 0xFFFFFF, dark: 0x1C1D20)
    static let ink = Color(light: 0x17181A, dark: 0xF4F3EF)
    static let secondary = Color(light: 0x62635F, dark: 0xA2A39F)
    static let line = Color(light: 0xDDDCD6, dark: 0x2B2D30)
    /// The filled part of a switch or a slider, and the chosen day of a date picker: the white on it must show, also in the dark.
    static let control = Color(light: 0x17181A, dark: 0x868884)
    /// A square of the mosaic with nothing in it.
    static let empty = Color(light: 0xE6E4DD, dark: 0x26282B)

    /// White reads on the dark ones at 4.5:1, black on the others.
    /// Given to the countries in order of first appearance (`Archive.Settings.colors`).
    static let countries: [Color] = [
        Color(light: 0xD7371F, dark: 0xD83C2A), Color(light: 0x2F63D0, dark: 0x3E71DD), Color(light: 0x29855C, dark: 0x3FA777),
        Color(light: 0x7B63D3, dark: 0x9A86E8), Color(light: 0xD98A12, dark: 0xEDA32F), Color(light: 0x118194, dark: 0x2FB0C4),
        Color(light: 0xC23A83, dark: 0xE35FA5), Color(light: 0x7A8B1E, dark: 0xA3B63C), Color(light: 0x8A5A3B, dark: 0xB98660),
        Color(light: 0x5B6B7F, dark: 0x8799AF), Color(light: 0xB5503F, dark: 0xDB8170), Color(light: 0x3E7F2E, dark: 0x6CB658),
    ]
    static func country(_ code: CountryCode, in colors: [String: Int]) -> Color {
        if code == .internationalWaters { return Color(light: 0x9DB4BE, dark: 0x4C626C) }
        return countries[(colors[code.rawValue] ?? abs(code.rawValue.unicodeScalars.reduce(0) { $0 &* 31 &+ Int($1.value) })) % countries.count]
    }
}

extension Color {
    init(light: UInt32, dark: UInt32) {
        self.init(uiColor: UIColor { traits in
            let v = traits.userInterfaceStyle == .dark ? dark : light
            return UIColor(red: CGFloat(v >> 16 & 255) / 255, green: CGFloat(v >> 8 & 255) / 255, blue: CGFloat(v & 255) / 255, alpha: 1)
        })
    }
}
