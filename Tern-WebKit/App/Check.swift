import Foundation

/// Tern --check: what this copy makes of its settings, without a window. For Tests/choices.py.
@MainActor func check() -> Never {
    let folder = URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent(".local/share/local.app.TernWebKit")
    let s = Settings.read(folder.appendingPathComponent("Settings.plist")).checked
    Core.search(s.searchAddress)
    var least = 99.0
    for hex in Palette.themes.map(\.seed) + ["000000", "FFFFFF", "FFFF00", "0000FF", "FF0000", "00FF00", "808080"] {
        for dark in [false, true] {
            let p = Palette.parts(Palette.rgb(hex)!, dark), on: Palette.C = dark ? (0.05, 0.06, 0.08) : (1, 1, 1)
            least = [least, Palette.contrast(p.text, p.frame), Palette.contrast(p.text, p.toolbar), Palette.contrast(p.text, p.field), Palette.contrast(p.text, p.page), Palette.contrast(p.faint, p.field), Palette.contrast(p.faint, p.toolbar), Palette.contrast(p.faint, p.page), Palette.contrast(p.accent, p.toolbar), Palette.contrast(on, p.accent)].min()!
        }
    }
    let file = (try? String(contentsOfFile: Bundle.main.bundlePath + "/Contents/Resources/trackers.txt", encoding: .utf8)) ?? ""
    let out: [String: Any] = ["theme": s.theme, "search": Address.parse("? a b&c")?.absoluteString ?? "", "contrast": least,
        "extensions": Extension.all(own: folder.appendingPathComponent("Extensions")).map(\.id),
        "bookmarks": ((try? Library.access(in: folder) { _ in })?.bookmarks ?? []).map(\.title),
        "trackers": file.split(separator: "\n").map(String.init).filter(Extension.host).count]
    print(String(data: try! JSONSerialization.data(withJSONObject: out), encoding: .utf8)!)
    exit(0)
}
