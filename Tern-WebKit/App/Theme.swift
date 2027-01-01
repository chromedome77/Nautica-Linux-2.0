import SwiftUI

/// Every colour of the window comes from one seed, so that any seed gives a readable theme.
struct Palette {
    typealias C = (r: Double, g: Double, b: Double)
    let frame: Color, toolbar: Color, field: Color, text: Color, faint: Color, accent: Color, onAccent: Color, page: Color, dark: Bool
    static let themes: [(name: String, seed: String)] = [("Classic", "5F6B7A"), ("Ocean", "1A73C7"), ("Teal", "0F8B8D"), ("Forest", "2E7D4F"), ("Olive", "7A7D2A"), ("Honey", "C98A1B"), ("Coral", "D9583F"), ("Rose", "C74375"), ("Plum", "7B4BB3"), ("Indigo", "4654C0"), ("Cocoa", "7A5542"), ("Ink", "23272E")]

    static func rgb(_ hex: String) -> C? { guard hex.count == 6, let n = Int(hex, radix: 16) else { return nil }; return (Double(n >> 16) / 255, Double(n >> 8 & 255) / 255, Double(n & 255) / 255) }
    static func mix(_ a: C, _ b: C, _ t: Double) -> C { (a.r + (b.r - a.r) * t, a.g + (b.g - a.g) * t, a.b + (b.b - a.b) * t) }
    static func light(_ c: C) -> Double { func l(_ v: Double) -> Double { v <= 0.04045 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4) }; return 0.2126 * l(c.r) + 0.7152 * l(c.g) + 0.0722 * l(c.b) }
    static func contrast(_ a: C, _ b: C) -> Double { let x = light(a), y = light(b); return (max(x, y) + 0.05) / (min(x, y) + 0.05) }
    static func readable(_ c: C, on: C, _ toward: C, _ least: Double) -> C { var t = 0.0, x = c; while contrast(x, on) < least, t < 1 { t += 0.04; x = mix(c, toward, t) }; return x }
    static func colour(_ c: C) -> Color { Color(red: c.r, green: c.g, blue: c.b) }
    static func parts(_ seed: C, _ dark: Bool) -> (frame: C, toolbar: C, field: C, text: C, faint: C, accent: C, page: C) {
        let white: C = (1, 1, 1), black: C = (0.07, 0.075, 0.085)
        let frame = mix(seed, dark ? black : (0.97, 0.985, 1), dark ? 0.86 : 0.85)
        let toolbar = mix(seed, dark ? (0.19, 0.20, 0.225) : white, dark ? 0.89 : 0.98)
        let field = mix(seed, dark ? black : white, dark ? 0.88 : 0.87)
        let text = readable(mix(seed, dark ? white : black, 0.9), on: frame, dark ? white : (0, 0, 0), 7), faint = readable(mix(text, toolbar, 0.35), on: field, text, 4.5)
        return (frame, toolbar, field, text, faint, readable(seed, on: toolbar, dark ? white : (0, 0, 0), 4.5), dark ? mix(seed, black, 0.92) : mix(seed, white, 0.97))
    }
    init(_ s: Settings, _ system: Bool) {
        dark = s.mode == "dark" || (s.mode == "auto" && system)
        let seed = Palette.rgb(s.theme == "Custom" ? s.custom : Palette.themes.first { $0.name == s.theme }?.seed ?? "5F6B7A") ?? (0.37, 0.42, 0.48)
        let p = Palette.parts(seed, dark), c = Palette.colour
        frame = c(p.frame); toolbar = c(p.toolbar); field = c(p.field); text = c(p.text); faint = c(p.faint); page = c(p.page)
        // Without a colour of its own, the button to press is the desktop's blue.
        accent = s.theme == "Classic" ? (dark ? Color(red: 0.36, green: 0.66, blue: 1) : Color(red: 0, green: 0.42, blue: 0.9)) : c(p.accent)
        onAccent = dark ? Color(red: 0.05, green: 0.06, blue: 0.08) : .white
    }
}
