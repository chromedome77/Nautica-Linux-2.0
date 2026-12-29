// The results as one HTML file that opens in every browser, with the pictures inside.
import Foundation

@MainActor struct Report {
	let bench: Bench
	private func safe(_ s: String) -> String { s.replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "<", with: "&lt;").replacingOccurrences(of: "\"", with: "&quot;") }
	private func table(_ head: [String], _ rows: [[String]]) -> String { "<div class=wide><table><thead><tr>" + head.map { "<th>\($0)</th>" }.joined() + "</tr></thead><tbody>" + rows.map { "<tr>" + $0.map { "<td>\(safe($0))</td>" }.joined() + "</tr>" }.joined() + "</tbody></table></div>" }

	func html() -> String {
		let info = bench.info, date = (bench.date ?? Date()).formatted(date: .long, time: .shortened)
		var out = "<!DOCTYPE html><html lang=en><head><meta charset=utf-8><meta name=viewport content='width=device-width,initial-scale=1'><title>PacificBench Report</title><style>\(Self.style)</style></head><body><main>"
		out += "<header><p class=eyebrow>PacificBench Report · \(date)</p><h1>\(safe(bench.processor))<br>\(safe(bench.graphics))</h1><p class=soft>\(info?.fast ?? 0) fast cores at \(one(info?.fastClock ?? 0)) GHz, \(info?.efficient ?? 0) efficient cores at \(one(info?.efficientClock ?? 0)) GHz · \(info?.memory ?? 0) GB of memory</p></header>"
		out += "<section class=cards>" + Group_.all.map { g in "<div class=card><span>\(safe(g.title))</span><b>\(bench.scores[g.id].map(whole) ?? "–")</b><small>\(safe(bench.note(g)))</small></div>" }.joined()
		if let c = bench.calm { out += "<div class=card><span>UI Latency</span><b>\(one(c.middle)) ms</b><small>\(c.short)</small></div>" }
		out += "</section><p class=soft>1,000 points are one fast core of a Core Ultra 7 265KF. For gaming, memory and storage, 10,000 points are the whole reference computer. These are not Geekbench’s points. \(bench.wrong.isEmpty ? "All \(bench.tasks.count) results had the right answer." : "Some results had a wrong answer.")</p>"
		out += load() + pictures()
		out += "<h2>Compared with other computers</h2><p class=soft>These are published results for the same chips. None of these computers was measured with PacificBench, and each list has a unit of its own.</p><p class=key><i class=mine></i>the chip in this computer <i class=mac></i>Mac <i class=pc></i>PC</p>"
		for c in comparisons { out += bars(c) }
		out += "<h2>All tasks</h2><h3>Processor</h3>" + table(["Task", "One core", "Efficient core", "All cores", "Speed of all cores"], bench.names("cpu").map { t in [t.name ?? ""] + ["single", "efficient", "multi"].map { bench.task(t.id ?? "", $0)?.points.map(whole) ?? "–" } + [bench.task(t.id ?? "", "multi").map(speed) ?? "–"] })
		for g in Group_.all.dropFirst(2) where !bench.names(g.id).isEmpty { out += "<h3>\(safe(g.title))</h3>" + table(["Task", "Points", "Speed"], bench.names(g.id).map { [$0.name ?? "", whole($0.points ?? 0), speed($0)] } + (g.id == "opencl" ? bench.tasks.filter { $0.mode == "transfer" }.map { [$0.name ?? "", "not counted", speed($0)] } : [])) }
		out += "<h2>How it works</h2>" + About.method.map { "<h3>\(safe($0.0))</h3><p>\(safe($0.1))</p>" }.joined() + "<dl>" + About.groups.map { "<dt>\(safe($0.0))</dt><dd>\(safe($0.1))</dd>" }.joined() + "</dl>"
		return out + "</main></body></html>"
	}

	private func bars(_ c: Comparison) -> String {
		let mine = c.mine(c.what == "Graphics" ? bench.graphics : bench.processor), most = c.entries.first?.value ?? 1
		var out = "<figure><figcaption><b>\(safe(c.what)) · \(safe(c.source))</b> <span>\(safe(c.unit))</span></figcaption>"
		for e in c.entries {
			let kind = e.id == mine?.id ? "mine" : e.family == .mac ? "mac" : "pc", p = mine.map { ((e.value / $0.value - 1) * 100).rounded() } ?? 0, difference = mine == nil || e.id == mine?.id ? "" : p == 0 ? "same" : (p > 0 ? "+" : "−") + whole(abs(p)) + " %"
			out += "<div class='bar \(kind)' title='\(safe(e.name)): \(whole(e.value)) \(safe(c.unit))\(e.runs.map { ", middle of \($0) results" } ?? "")'><span>\(safe(e.name))</span><i><u style='width:\(one(e.value / most * 100).replacingOccurrences(of: ",", with: "."))%'></u></i><b>\(whole(e.value))</b><em>\(difference)</em></div>"
		}
		return out + "<p class=note>\(safe(c.note)) Sources: " + c.links.map { "<a href='\($0.1)'>\(safe($0.0))</a>" }.joined(separator: ", ") + "</p></figure>"
	}

	private func load() -> String {
		guard bench.load.count > 4 else { return "" }
		let last = Double(bench.load.last?.second ?? 1)
		func chart(_ title: String, _ a: [(Int, Double)], _ b: [(Int, Double)], _ low: Double, _ high: Double, _ unit: String) -> String {
			func x(_ s: Int) -> Int { Int(36 + Double(s) / last * 434) }
			func line(_ points: [(Int, Double)], _ kind: String) -> String { "<polyline class=\(kind) points='" + points.map { "\(x($0.0)),\(Int(170 - (min(max($0.1, low), high) - low) / (high - low) * 155))" }.joined(separator: " ") + "'/>" }
			let marks = (0...4).map { i in let v = low + (high - low) * Double(i) / 4, y = 170 - 155 * i / 4; return "<line x1=36 x2=470 y1=\(y) y2=\(y) /><text x=30 y=\(y + 4) text-anchor=end>\(whole(v))</text>" }.joined()
			let wide = max(1, Int(434 / last) + 1), hover = zip(a, b).map { p, q in "<rect x=\(x(p.0) - wide / 2) y=10 width=\(wide) height=165><title>Second \(p.0): processor \(whole(p.1))\(unit), graphics card \(whole(q.1))\(unit)</title></rect>" }.joined()
			return "<figure><figcaption><b>\(title)</b></figcaption><svg viewBox='0 0 480 195' role=img aria-label='\(title)'>\(marks)<text x=36 y=188>0 s</text><text x=470 y=188 text-anchor=end>\(whole(last)) s</text>\(line(a, "c1"))\(line(b, "c2"))\(hover)</svg><p class=key><i class=c1></i>Processor <i class=c2></i>Graphics card</p></figure>"
		}
		let heat = bench.load, c = bench.kept(\.cpuRate), g = bench.kept(\.gpuRate)
		var out = "<h2>Sustained load</h2><p>All cores and the graphics card worked at full load for \(whole(last)) seconds. At the end the processor kept \(bench.left(\.cpuRate).map { one($0) } ?? "–") % of its first speed, and the graphics card \(bench.left(\.gpuRate).map { one($0) } ?? "–") %."
		if let l = bench.loaded { out += " Under this load a picture of the app’s window needed \(one(l.middle)) ms to the screen, and the window showed \(whole(l.rate)) pictures a second."; if let c = bench.calm { out += " Without the load it was \(one(c.middle)) ms and \(whole(c.rate)) pictures." } }
		if let hot = bench.hot { out += "</p><p><b>\(hot)</b>" }
		if let stutter = bench.stutter { out += "</p><p><b>\(stutter)</b>" }
		out += "</p><div class=two>" + chart("Speed, in percent of the first seconds", c, g, (c + g).allSatisfy { $0.1 >= 80 } ? 80 : 0, 120, " %") + chart("Temperature, in °C", heat.map { ($0.second ?? 0, $0.cpuTemp ?? 0) }, heat.map { ($0.second ?? 0, $0.gpuTemp ?? 0) }, 0, 120, " °C") + "</div>"
		return out
	}
	private func pictures() -> String {
		let words = ["Architecture": "Architectural rendering, with Vulkan", "Particles": "Particle simulation", "Photo": "Photographic processing: before and after", "Desktop": "Desktop compositing"]
		let all = bench.scenes.compactMap { u in (try? Data(contentsOf: u)).map { (u.deletingPathExtension().lastPathComponent, $0.base64EncodedString()) } }
		return all.isEmpty ? "" : "<h2>Scenes drawn by the engine</h2><div class=two>" + all.map { "<figure class=pic><img alt='\(words[$0.0] ?? "")' src='data:image/png;base64,\($0.1)'><figcaption>\(words[$0.0] ?? "")</figcaption></figure>" }.joined() + "</div>"
	}

	private static let style = """
	:root{--page:#f9f9f9;--card:#fff;--ink:#191919;--soft:#666;--line:#e7e7e7;--mine:#257de0;--mac:#f47230;--pc:#b9bcc4;--c1:#257de0;--c2:#f47230}
	@media(prefers-color-scheme:dark){:root{--page:#0b0b0b;--card:#191919;--ink:#efefef;--soft:#9c9c9c;--line:#303030;--mine:#338ced;--mac:#e76624;--pc:#5d6069;--c1:#338ced;--c2:#e76624}}
	*{box-sizing:border-box}body{margin:0;background:var(--page);color:var(--ink);font:15px/1.55 Inter,-apple-system,system-ui,sans-serif}main{max-width:1060px;margin:auto;padding:40px 20px 80px}h1{font-size:30px;line-height:1.25;margin:4px 0 8px}h2{font-size:21px;margin:46px 0 8px}h3{font-size:16px;margin:26px 0 8px}.eyebrow,.soft,.note,small,figcaption span,.bar em{color:var(--soft)}.eyebrow{margin:0}
	.cards{display:grid;grid-template-columns:repeat(auto-fill,minmax(220px,1fr));gap:12px;margin:26px 0 12px}.card{background:var(--card);border:1px solid var(--line);border-radius:12px;padding:14px 16px;display:flex;flex-direction:column}.card span{font-size:13px;color:var(--soft)}.card b{font-size:27px;line-height:1.35}
	.two{display:grid;grid-template-columns:repeat(auto-fit,minmax(min(100%,420px),1fr));gap:16px}figure{margin:16px 0;background:var(--card);border:1px solid var(--line);border-radius:12px;padding:16px}.pic{padding:0;overflow:hidden;margin:0}.pic img{width:100%;display:block}.pic figcaption{padding:10px 14px;font-size:14px}
	.bar{display:grid;grid-template-columns:minmax(120px,230px) 1fr 74px 58px;gap:10px;align-items:center;font-size:13px;padding:2px 0}.bar i{height:14px;display:block}.bar u{display:block;height:100%;background:var(--pc);border-radius:0 4px 4px 0}.bar.mac u{background:var(--mac)}.bar.mine u{background:var(--mine)}.bar.mine span,.bar.mine b{font-weight:700}.bar b{font-weight:400;text-align:right;font-variant-numeric:tabular-nums}.bar em{font-style:normal;text-align:right;font-variant-numeric:tabular-nums}
	.key{font-size:13px;color:var(--soft)}.key i{display:inline-block;width:12px;height:12px;border-radius:3px;margin:0 6px -1px 14px;background:var(--pc)}.key i:first-child{margin-left:0}.key i.mine{background:var(--mine)}.key i.mac{background:var(--mac)}.key i.c1{background:var(--c1)}.key i.c2{background:var(--c2)}.note{font-size:12.5px;margin:12px 0 0}a{color:var(--mine)}
	svg{width:100%;display:block;margin-top:8px}svg line{stroke:var(--line)}svg text{fill:var(--soft);font-size:11px}svg rect{fill:transparent}svg rect:hover{fill:var(--soft);fill-opacity:.18}polyline{fill:none;stroke-width:2;stroke-linejoin:round}polyline.c1{stroke:var(--c1)}polyline.c2{stroke:var(--c2)}
	.wide{overflow-x:auto;background:var(--card);border:1px solid var(--line);border-radius:12px}table{border-collapse:collapse;width:100%;font-size:14px}th,td{padding:7px 14px;text-align:right;white-space:nowrap;font-variant-numeric:tabular-nums}th:first-child,td:first-child{text-align:left}th{color:var(--soft);font-weight:500;font-size:12.5px}tbody tr{border-top:1px solid var(--line)}
	@media(max-width:640px){.bar{grid-template-columns:128px 1fr 54px 46px;gap:7px;font-size:12px}h1{font-size:25px}}
	dl{display:grid;grid-template-columns:minmax(120px,200px) 1fr;gap:8px 18px}dt{font-weight:600}dd{margin:0;color:var(--soft)}
	"""
}
