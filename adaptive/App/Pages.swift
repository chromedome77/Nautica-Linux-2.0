import SwiftUI
import Charts

struct Overview: View {
	@EnvironmentObject private var engine: EngineLink
	private struct Dot: Identifiable { let id: String, minute: Double, value: Double, who: String }
	private var dots: [Dot] {
		let r = engine.state.readings, end = r.last?.time ?? 0
		return r.enumerated().flatMap { n, x in [Dot(id: "c\(n)", minute: (x.time - end) / 60, value: x.cpu, who: "Processor")] + (x.gpu.map { [Dot(id: "g\(n)", minute: (x.time - end) / 60, value: $0, who: "Graphics card")] } ?? []) }
	}
	var body: some View {
		let r = engine.state.readings.last
		VStack(alignment: .leading, spacing: 8) {
			Picker("Mode", selection: Binding(get: { engine.settings.mode }, set: { m in engine.choose { $0.mode = m } })) { ForEach(Mode.allCases) { Text($0.title).tag($0) } }.pickerStyle(.segmented).labelsHidden()
			Quiet(engine.settings.mode.explains)
		}
		if engine.on, let r {
			HStack(spacing: 12) {
				Card(title: "Processor", symbol: "cpu", value: whole(r.cpu) + " %", note: r.cpuTemp.map { whole($0) + " °C" } ?? "temperature unknown")
				Card(title: "Programs waiting", symbol: "hourglass", value: whole(r.waiting) + " %", note: "of the time, for the processor")
				Card(title: "Graphics card", symbol: "bolt", value: r.gpu.map { whole($0) + " %" } ?? "–", note: [r.gpuTemp.map { whole($0) + " °C" }, r.gpuPower.map { whole($0) + " W" }].compactMap { $0 }.joined(separator: " · "))
				Card(title: "Graphics memory", symbol: "memorychip", value: r.gpuMemory.map(size) ?? "–", note: r.gpuMemoryTotal.map { "of " + size($0) } ?? "unknown")
			}
			ForEach(engine.state.changes) { c in
				HStack { Label("\(c.title): \(c.detail)", systemImage: "wand.and.stars"); Spacer(); if let b = c.before, let a = c.after { Text("small steps \(one(b)) → \(one(a)) ms").foregroundStyle(.secondary).monospacedDigit() }; Button("Take Back") { engine.ask("undo") } }
			}
			Text("What stands out").font(.headline)
			if engine.state.findings.isEmpty { Quiet("Nothing. Everything runs as it should.") }
			else { Rows(items: engine.state.findings) { f in Found(finding: f) } }
			Text("Load, in percent").font(.headline)
			Chart(dots) { d in LineMark(x: .value("Minutes", d.minute), y: .value("Load", d.value)).foregroundStyle(by: .value("Part", d.who)) }
				.chartForegroundStyleScale(["Processor": Color.blue, "Graphics card": Color.orange]).chartYScale(domain: 0...100).chartXAxisLabel("Minutes").frame(height: 170)
			Quiet("The engine itself uses \(engine.state.ownCPU.formatted(.number.precision(.fractionLength(2)))) % of one core and \(size(engine.state.ownMemory)) of memory. It has been running since \(time(engine.state.started)).").font(.system(size: 11))
		}
	}
}
struct Found: View {
	let finding: Finding
	var body: some View {
		HStack(alignment: .top, spacing: 12) {
			Image(systemName: finding.level == .problem ? "exclamationmark.triangle" : finding.level == .notice ? "info.circle" : "circle").foregroundStyle(finding.level == .problem ? Color.orange : Color.secondary).frame(width: 18)
			VStack(alignment: .leading, spacing: 3) {
				Text(finding.title).fontWeight(.medium)
				Quiet(finding.detail).font(.system(size: 12))
				if !finding.advice.isEmpty { Quiet(finding.advice).font(.system(size: 12)) }
			}
		}
	}
}

struct Improvements: View {
	@EnvironmentObject private var engine: EngineLink
	var body: some View {
		Quiet("Each change is tried on this computer first, in turns with and without it. It may be used only if the gain is larger than the noise. All of them can be taken back at any time.")
		ForEach(Policy.allCases) { p in One(policy: p, trial: engine.state.trials.last { $0.policy == p && $0.system == engine.state.system }) }
	}
	struct One: View {
		@EnvironmentObject private var engine: EngineLink
		let policy: Policy, trial: Trial?
		private var approved: Bool { engine.settings.approved.contains(policy) }
		private var verdict: (String, String) {
			switch trial?.verdict { case .proved: ("Proved on this computer", "checkmark.circle"); case .noGain: ("No gain here, so it is not used", "minus.circle"); case .worse: ("Makes things worse here, so it is not used", "xmark.circle"); case .tooCostly: ("Helps, but costs too much, so it is not used", "minus.circle"); case .stopped: ("The trial could not be finished", "questionmark.circle"); case nil: ("Not tried yet", "circle.dashed") }
		}
		var body: some View {
			VStack(alignment: .leading, spacing: 12) {
				HStack(alignment: .top) {
					VStack(alignment: .leading, spacing: 4) { Text(policy.title).font(.headline); Quiet(policy.explains) }
					Spacer()
					Button(trial == nil ? "Try It" : "Try Again") { engine.ask("trial \(policy.rawValue)") }.disabled(!engine.on || engine.doing).help("About 30 seconds of full load")
				}
				Label(verdict.0, systemImage: verdict.1).foregroundStyle(trial?.verdict == .proved ? Color.green : Color.secondary)
				if let t = trial, t.verdict != .stopped {
					let a = middle(t.without), b = middle(t.with), top = max(a, b, t.calm ?? 0)
					Text(t.what).font(.system(size: 12)).foregroundStyle(.secondary)
					bar("Without", a, top, .gray, t.unit); bar("With", b, top, .blue, t.unit)
					if let c = t.calm { bar("Calm computer", c, top, .gray.opacity(0.5), t.unit) }
					if let a = t.lateWithout, let b = t.lateWith { Text("Pictures of the desktop that would come late: \(one(a * 100)) % without, \(one(b * 100)) % with it.").font(.system(size: 12)).foregroundStyle(.secondary) }
					Text("Gain \(one(t.gain * 100)) %, in 95 of 100 cases between \(one(t.low * 100)) and \(one(t.high * 100)) %\(t.cost > 0 ? ". The background work loses \(one(t.cost * 100)) %" : ""). Tried \(time(t.date)), \(t.without.count) rounds.").font(.system(size: 11)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
				}
				if engine.settings.mode == .manual, trial?.verdict == .proved {
					Toggle("Approved", isOn: Binding(get: { approved }, set: { yes in engine.choose { $0.approved.removeAll { $0 == policy }; if yes { $0.approved.append(policy) } } }))
				}
				if engine.state.paused.contains(policy) { HStack { Quiet("Paused for an hour."); Button("Use Again") { engine.ask("resume") } } }
			}
			.padding(16).frame(maxWidth: .infinity, alignment: .leading).background(Color.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 12))
		}
		private func bar(_ name: String, _ v: Double, _ top: Double, _ c: Color, _ unit: String) -> some View {
			HStack(spacing: 10) {
				Text(name).frame(width: 100, alignment: .leading)
				GeometryReader { g in RoundedRectangle(cornerRadius: 4).fill(c).frame(width: max(3, g.size.width * v / max(top, 0.001))) }.frame(height: 14)
				Text("\(one(v)) \(unit)").monospacedDigit().frame(width: 80, alignment: .trailing)
			}
			.font(.system(size: 12))
		}
	}
}

struct Memory: View {
	@EnvironmentObject private var engine: EngineLink
	@State private var asked: Int32?
	private var leaks: [Grower] { engine.state.growers.filter { $0.kind == .leak } }
	var body: some View {
		VStack(alignment: .leading, spacing: 6) {
			Toggle("Watchdog", isOn: Binding(get: { engine.guarded }, set: { engine.guards($0) })).toggleStyle(.switch).disabled(engine.working).font(.headline)
			Quiet("Before the memory runs out, it pauses the program that grows, and asks what to do with it. It ends one only when almost nothing is left. It never touches the desktop itself.")
			if engine.guarded, let g = engine.guardian { Text("\(size(g.available)) of \(size(g.total)) are available.\(g.paused.isEmpty ? "" : " Paused: \(g.paused.joined(separator: ", ")).")").font(.system(size: 12)).monospacedDigit() }
		}
		Text("Leaks").font(.headline)
		Quiet("The engine looks every five minutes. After two hours of work it can tell whether a program needs more and more memory, or only fills a cache. Then a notification names it.")
		if leaks.isEmpty { Label("No program looks like a leak", systemImage: "checkmark.circle").foregroundStyle(.secondary) }
		Text("Largest programs").font(.headline)
		if engine.state.growers.isEmpty { Quiet("Nothing measured yet.") }
		Rows(items: Array(engine.state.growers.prefix(14))) { g in
			HStack {
				VStack(alignment: .leading, spacing: 2) { Text(g.name); Text("Process \(g.pid)\(g.graphics ? ", on the graphics card" : "")").font(.system(size: 11)).foregroundStyle(.secondary) }
				Spacer()
				Text(g.hours < 2 ? "too early to tell" : g.kind == .leak ? "probably a leak, \(size(g.perHour)) an hour" : g.kind == .cache ? "grew, then stayed" : "steady").foregroundStyle(g.kind == .leak ? Color.orange : Color.secondary)
				Text(size(g.now)).monospacedDigit().frame(width: 80, alignment: .trailing)
				if !g.graphics { Button("Ask Codex") { engine.ask("leak \(g.pid) ask"); asked = g.pid }.disabled(!engine.on || asked == g.pid) }
			}
		}
		Quiet("Codex gets the name, the sizes and the times, and the source code if the program belongs to Pacific. It can’t open or change anything. Its answer is a suggestion.")
		ForEach(engine.reports) { r in
			VStack(alignment: .leading, spacing: 8) {
				Text("Codex on \(r.name), \(time(r.date.timeIntervalSince1970))").font(.headline)
				Text(r.text).font(.system(size: 12)).textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
				if r.change { Quiet("A change to the source lies in \(Place.leaks)/\(r.name).diff. It was not tried.").font(.system(size: 12)) }
			}
		}
		Text("Shader caches").font(.headline)
		if engine.state.shaders.isEmpty { Quiet("None were found.") }
		Rows(items: engine.state.shaders) { s in
			HStack {
				VStack(alignment: .leading, spacing: 2) { Text(s.name); Text("\(s.files) files, \(s.fresh) of them new or changed within an hour").font(.system(size: 11)).foregroundStyle(.secondary) }
				Spacer()
				if s.old > 0 { Text("\(size(s.old)) from before this driver").foregroundStyle(.secondary) }
				Text(size(s.bytes)).monospacedDigit().frame(width: 80, alignment: .trailing)
			}
		}
	}
}

struct Speed: View {
	@EnvironmentObject private var engine: EngineLink
	var body: some View {
		HStack(alignment: .top) {
			VStack(alignment: .leading, spacing: 4) { Text("Tasks of PacificBench").font(.headline); Quiet("Measured now and again after an update of the system, they show what became slower.") }
			Spacer(); Button("Measure") { engine.ask("baseline") }.disabled(!engine.on || engine.doing).help("About a minute of full load")
		}
		if let b = engine.state.baseline {
			let a = engine.state.earlier
			Rows(items: [Line("Measured", time(b.date)), Line("System", b.system), Line("Tasks", "\(b.middle.count), usual spread \(one(middle(Array(b.spread.values)) * 100)) %")] + (a.map { a in let r = b.middle.compactMap { k, v in a.middle[k].map { v / $0 } }; return [Line("Before the last update", a.system), Line("Now compared with it", "\(one((middle(r) - 1) * 100)) % in the middle")] } ?? [])) { l in
				HStack(alignment: .top) { Text(l.name).foregroundStyle(.secondary).frame(width: 170, alignment: .leading); Text(l.value).fixedSize(horizontal: false, vertical: true) }
			}
		} else { Quiet("Not measured yet.") }
		HStack(alignment: .top) {
			VStack(alignment: .leading, spacing: 4) { Text("Pictures of this window").font(.headline); Quiet("How long a picture takes to the screen, and how many refreshes show a new one. Try it while something heavy runs.") }
			Spacer(); Button("Measure") { engine.pictures() }.disabled(engine.measuring)
		}
		if engine.measured.isEmpty { Quiet("Not measured yet.") }
		else {
			Rows(items: Array(engine.measured.prefix(8))) { p in
				HStack {
					VStack(alignment: .leading, spacing: 2) { Text(time(p.date)); if let g = p.gpu { Text("graphics card \(whole(g)) % busy").font(.system(size: 11)).foregroundStyle(.secondary) } }
					Spacer()
					Text("\(one(p.middle)) ms · 95 of 100 within \(one(p.most)) ms").monospacedDigit()
					Text(p.missed.map { "\(one($0)) % dropped at \(whole(p.hertz ?? 0)) Hz" } ?? "\(whole(p.rate)) pictures/s").foregroundStyle(.secondary).monospacedDigit().frame(width: 190, alignment: .trailing)
				}
			}
		}
	}
	struct Line: Identifiable { let name: String, value: String; var id: String { name }; init(_ n: String, _ v: String) { name = n; value = v } }
}

struct History: View {
	@EnvironmentObject private var engine: EngineLink
	private struct Item: Identifiable { let id: Int, e: Entry }
	private static let names = ["applied": "Changed", "checked": "Checked", "undone": "Taken back", "regression": "Made it slower", "trial": "Tried", "mode": "Mode", "started": "Engine started", "stopped": "Engine stopped", "baseline": "Speed measured", "recovering": "Recovered", "unreadable": "Put aside", "failed": "Failed", "paused": "Program paused", "ended": "Program ended", "continued": "Continued", "low": "Memory low", "files": "Temporary files", "leak": "Memory leak", "asked": "Codex asked"]
	var body: some View {
		Quiet("Everything that was changed, tried and taken back. Lines are only ever added.")
		if engine.entries.isEmpty { Quiet("Nothing yet.") }
		Rows(items: Array(engine.entries.prefix(60).enumerated()).map { Item(id: $0.offset, e: $0.element) }) { i in
			HStack(alignment: .top) {
				Text(time(i.e.time)).foregroundStyle(.secondary).monospacedDigit().frame(width: 160, alignment: .leading)
				Text(Self.names[i.e.what] ?? i.e.what).fontWeight(.medium).frame(width: 120, alignment: .leading)
				Text([i.e.policy?.title, ["paused", "ended", "continued", "low", "leak", "asked"].contains(i.e.what) ? i.e.id : nil, i.e.what == "mode" ? Mode(rawValue: i.e.id)?.title : nil, i.e.detail, i.e.before.map { b in "small steps \(one(b))" + (i.e.after.map { " → \(one($0)) ms" } ?? " ms") }, i.e.by == "recovery" ? "by the recovery program" : nil].compactMap { $0 }.joined(separator: " · ")).fixedSize(horizontal: false, vertical: true)
			}
			.font(.system(size: 12))
		}
	}
}

struct Computer: View {
	@EnvironmentObject private var engine: EngineLink
	var body: some View {
		Quiet("What the engine can measure and change here, found out by trying. What doesn’t work is not pretended.")
		Rows(items: engine.state.capabilities) { c in
			HStack(alignment: .top, spacing: 12) {
				Image(systemName: c.can == .yes ? "checkmark.circle" : c.can == .partly ? "circle.lefthalf.filled" : "xmark.circle").foregroundStyle(c.can == .yes ? Color.green : Color.secondary).frame(width: 18)
				VStack(alignment: .leading, spacing: 2) { Text(c.name).fontWeight(.medium); Quiet(c.detail).font(.system(size: 12)) }
			}
		}
	}
}
