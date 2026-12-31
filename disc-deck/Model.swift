import Foundation
/// A device read from its property list: geometry stays, a theme replaces colours of its materials, or, given as a dictionary, any of their values.
struct Model {
    struct Node { var name: String, parent: Int32, pivot, axis, range, travel: [Float], press, rest: Float }
    let nodes: [Node], parts: [String], themes: [String], labels: [String: Int32], studio: Studio, home: Eye, straight: Eye, alone: Float
    /// `kind` picks the machine; `reel`, `controls` and `lamps` are there when the device has reels or was built from Devices/controls.py. `tall` is height by width of its own window, `width` that window's first size, `rise` moves the picture up in it.
    let kind: String, reel: [String: Any], controls: [String: Any], units: [Any], lamps: [String: Int], tall, width: Double, rise: Float
    private let raw: [String: Any], names: [String], outlines: [Float]
    init(_ url: URL) throws {
        guard let r = try PropertyListSerialization.propertyList(from: Data(contentsOf: url), format: nil) as? [String: Any], let n = r["nodes"] as? [[String: Any]], let s = r["solids"] as? [[String: Any]], let l = r["labels"] as? [[String: Any]], let m = r["materials"] as? [String: Any], let light = r["studio"] as? [String: Any], let eye = r["eye"] as? [String: Any], !n.isEmpty, n.count <= 64 else { throw CocoaError(.fileReadCorruptFile) }
        raw = r; names = m.keys.sorted()
        nodes = n.map { d in func f(_ k: String, _ z: [Float]) -> [Float] { let v = Model.floats(d[k]); return v.count == z.count ? v : z }
            return Node(name: d["name"] as? String ?? "", parent: Int32(d["parent"] as? Int ?? -1), pivot: f("pivot", [0, 0, 0]), axis: f("axis", [0, 0, 0]), range: f("range", [0, 0]), travel: f("travel", [0, 0, 0]), press: Model.float(d["press"]), rest: Model.float(d["rest"])) }
        parts = s.map { $0["part"] as? String ?? "" }; themes = (r["themes"] as? [String: Any] ?? [:]).keys.sorted { [first = r["first"] as? String] a, b in a == first || b != first && a < b }
        labels = Dictionary(l.enumerated().compactMap { i, d in (d["id"] as? String).flatMap { $0.isEmpty ? nil : ($0, Int32(i)) } }, uniquingKeysWith: { a, _ in a })
        let k = Model.floats(light["key"]), g = Model.floats(light["ground"]), h = Model.floats(eye["home"]), f = Model.floats(eye["straight"]), z = Model.float(eye["middle"]); guard k.count == 3, g.count == 3, h.count == 4, f.count == 2 else { throw CocoaError(.fileReadCorruptFile) }
        studio = Studio(key: (k[0], k[1], k[2]), fill: Model.float(light["fill"]), ground: (g[0], g[1], g[2]), shadow: Model.float(light["shadow"]), reach: Model.float(light["reach"]), bare: 0)
        home = Eye(yaw: h[0], pitch: h[1], roll: 0, fov: 24, distance: h[2], tx: 0, ty: h[3], tz: z, sx: 0, sy: 0, flat: 0); straight = Eye(yaw: 0, pitch: 0, roll: 0, fov: 24, distance: f[0], tx: 0, ty: f[1], tz: z, sx: 0, sy: 0, flat: 1)
        alone = Model.float(eye["alone"]); kind = r["kind"] as? String ?? "lid"; reel = r["reel"] as? [String: Any] ?? [:]; units = r["units"] as? [Any] ?? []; controls = r["controls"] as? [String: Any] ?? [:]; lamps = (r["lamps"] as? [String: Any] ?? [:]).mapValues { ($0 as? NSNumber)?.intValue ?? 0 }; let t = Model.float(eye["tall"]), q = Model.float(eye["width"]); tall = t > 0 ? Double(t) : 0.921; width = q > 0 ? Double(q) : 760; rise = eye["rise"] == nil ? -0.06 : Model.float(eye["rise"]); outlines = Model.floats(r["outlines"])
    }
    static func float(_ v: Any?) -> Float { (v as? NSNumber)?.floatValue ?? 0 }
    static func floats(_ v: Any?) -> [Float] { (v as? [Any] ?? []).map { float($0) } }
    static func linear(_ hex: String) -> [Float] { let n = Int(hex.dropFirst(), radix: 16) ?? 0; return [16, 8, 0].map { let c = Float(n >> $0 & 255) / 255; return c <= 0.04045 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4) } }
    private func paint(_ theme: String) -> [Material] {
        let colours = (raw["themes"] as? [String: Any])?[theme] as? [String: Any] ?? [:], m = raw["materials"] as! [String: Any]
        let paint = names.map { n -> Material in let d = (m[n] as? [String: Any] ?? [:]).merging(colours[n] as? [String: Any] ?? [:]) { $1 }, c = Model.linear(colours[n] as? String ?? d["color"] as? String ?? "#ff00ff"); func f(_ k: String) -> Float { Model.float(d[k]) }
            return Material(r: c[0], g: c[1], b: c[2], rough: f("rough"), metal: f("metal"), grain: f("grain"), size: f("size"), glow: f("glow"), alpha: f("alpha"), finish: Int32(f("finish"))) }
        return paint }
    /// Only the materials, for a quick look at a theme.
    func tint(_ device: OpaquePointer, _ theme: String) { let p = paint(theme); deviceMaterials(device, p, Int32(p.count)) }
    func load(_ device: OpaquePointer, theme: String, texts: [String: String]) -> Bool {
        let colours = (raw["themes"] as? [String: Any])?[theme] as? [String: Any] ?? [:], paint = paint(theme)
        let solids = (raw["solids"] as! [[String: Any]]).compactMap { d -> Solid? in let b = Model.floats(d["box"]), h = Model.floats(d["hole"]); guard b.count == 8, h.count == 5, let q = names.firstIndex(of: d["material"] as? String ?? "") else { return nil }
            return Solid(node: Int32(Model.float(d["node"])), kind: Int32(Model.float(d["kind"])), material: Int32(q), axis: Int32(Model.float(d["axis"])), x: b[0], y: b[1], z: b[2], w: b[3], h: b[4], d: b[5], r: b[6], bevel: b[7], a: h[0], b: h[1], c: h[2], e: h[3], f: h[4]) }
        guard solids.count == parts.count else { return false }
        var kept: [UnsafeMutablePointer<CChar>?] = []; defer { kept.forEach { free($0) } }
        let words = (raw["labels"] as! [[String: Any]]).compactMap { d -> Label? in let b = Model.floats(d["box"]); guard b.count == 5 else { return nil }
            let c = Model.linear((d["themed"] as? Bool == true ? colours["ink"] as? String : nil) ?? d["color"] as? String ?? "#000000"); let p = strdup(texts[d["id"] as? String ?? ""] ?? d["text"] as? String ?? ""); kept.append(p)
            return Label(node: Int32(Model.float(d["node"])), axis: Int32(Model.float(d["axis"])), x: b[0], y: b[1], z: b[2], w: b[3], h: b[4], size: Model.float(d["size"]), r: c[0], g: c[1], b: c[2], glow: Model.float(d["glow"]), weight: Int32(Model.float(d["weight"])), align: Int32(Model.float(d["align"])), text: UnsafePointer(p)) }
        return deviceModel(device, solids, Int32(solids.count), paint, Int32(paint.count), words, Int32(words.count), outlines, Int32(outlines.count)) == 1
    }
}
