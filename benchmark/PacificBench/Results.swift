// The scores, how the desktop responds, and what each task reached.
import SwiftUI
import PacificApp

struct Results: View {
	let window: WindowSession<Bench>
	@EnvironmentObject private var bench: Bench
	var body: some View {
		ScrollView {
			VStack(alignment: .leading, spacing: 20) {
				header
				if let problem = bench.problem { Label(problem, systemImage: "exclamationmark.triangle").foregroundStyle(.red).accessibilityLabel(bench.failureStatus) }
				if let message = bench.message { Label(message, systemImage: "checkmark.circle").foregroundStyle(.secondary).accessibilityLabel(message) }
				if bench.running {
					VStack(alignment: .leading, spacing: 6) {
						ProgressView(value: bench.progress)
						Text(bench.doing + " This takes a bit more than a minute. Other programs that work now make the results worse.").font(.callout).foregroundStyle(.secondary)
					}
				}
				LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 12), count: 4), spacing: 12) {
					ForEach(Group_.all) { g in Score(group: g, points: bench.score(g.id), note: bench.note(g)) }
					DesktopCard(calm: bench.calm)
				}
				if !bench.names("cpu").isEmpty { processor }
				ForEach(Group_.all.dropFirst(2)) { g in if !bench.names(g.id).isEmpty { table(g) } }
				if let date = bench.date { Text("Measured on \(date.formatted(date: .long, time: .shortened)). 1,000 points are one fast core of a Core Ultra 7 265KF. For gaming, memory and storage, 10,000 points are the whole reference computer. These are not Geekbench’s points.").font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true) }
			}
			.padding(24).frame(maxWidth: .infinity, alignment: .leading)
		}
	}

	private var header: some View {
		HStack(alignment: .top) {
			VStack(alignment: .leading, spacing: 3) {
				Text(bench.processor.isEmpty ? "This Computer" : bench.processor).font(.title2).fontWeight(.semibold)
				if let i = bench.info { Text(about(i)).foregroundStyle(.secondary); Text(bench.graphics.isEmpty ? "No graphics card with OpenCL" : bench.graphics).foregroundStyle(.secondary) }
			}
			Spacer()
			if bench.running { window.button(.stop).controlSize(.large) }
			else {
				if !bench.scores.isEmpty { window.button(.save).controlSize(.large).accessibilityHint("Save an HTML report in Documents") }
				window.button(.run).controlSize(.large)
			}
		}
	}
	private func about(_ i: Line) -> String {
		func clock(_ v: Double?) -> String { one(v ?? 0) + " GHz" }
		let few = (i.efficient ?? 0) > 0 ? "\(i.fast ?? 0) fast cores at \(clock(i.fastClock)), \(i.efficient ?? 0) efficient cores at \(clock(i.efficientClock))" : "\(i.fast ?? 0) cores at \(clock(i.fastClock))"
		return few + " · \(i.memory ?? 0) GB of memory"
	}

	private var processor: some View {
		let two = (bench.info?.efficient ?? 0) > 0
		return Section_(title: "Processor") {
			Row(cells: ["Task", "One core", two ? "Efficient core" : nil, "All cores", "Speed of all cores"], style: .head)
			ForEach(["Integer", "Floating Point"], id: \.self) { kind in
				Divider()
				Row(cells: [kind == "Integer" ? "Whole numbers" : "Numbers with a decimal point", points("single " + kind), two ? points("efficient " + kind) : nil, points("multi " + kind), ""], style: .group)
				ForEach(bench.names("cpu").filter { $0.kind == kind }, id: \.id) { t in
					Divider()
					Row(cells: [t.name, points(t, "single"), two ? points(t, "efficient") : nil, points(t, "multi"), bench.task(t.id ?? "", "multi").map(speed) ?? "–"], style: .plain)
				}
			}
		}
	}
	private func table(_ g: Group_) -> some View {
		Section_(title: g.title) {
			Row(cells: ["Task", nil, nil, "Points", "Speed"], style: .head)
			ForEach(bench.names(g.id), id: \.id) { t in Divider(); Row(cells: [t.name, nil, nil, whole(t.points ?? 0), speed(t)], style: .plain) }
			if g.id == "opencl" { ForEach(bench.tasks.filter { $0.mode == "transfer" }, id: \.id) { t in Divider(); Row(cells: [t.name, nil, nil, "not counted", speed(t)], style: .plain) } }
		}
	}
	private func points(_ mode: String) -> String { bench.scores[mode].map(whole) ?? "–" }
	private func points(_ t: Line, _ mode: String) -> String { bench.task(t.id ?? "", mode)?.points.map(whole) ?? "–" }
}

struct Section_<Content: View>: View {
	let title: String; @ViewBuilder let content: () -> Content
	var body: some View {
		VStack(alignment: .leading, spacing: 8) { Text(title).font(.headline); VStack(spacing: 0) { content() }.background(.quaternary.opacity(0.35), in: RoundedRectangle(cornerRadius: 10)) }
	}
}

struct Card<Content: View>: View {
	let title: String, symbol: String, note: String; @ViewBuilder let content: () -> Content
	var body: some View {
		VStack(alignment: .leading, spacing: 5) {
			HStack(spacing: 6) { Image(systemName: symbol); Text(title).fontWeight(.medium) }.font(.callout).foregroundStyle(.secondary)
			content()
			Text(note).font(.caption).foregroundStyle(.secondary).lineLimit(1)
		}
		.padding(14).frame(maxWidth: .infinity, alignment: .leading).background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 12))
	}
}
struct Score: View {
	let group: Group_, points: Double?, note: String
	var body: some View { Card(title: group.title, symbol: group.symbol, note: note) { Text(points.map(whole) ?? "–").accessibilityLabel(group.title + (points.map { " " + whole($0) + " points" } ?? " unmeasured")).font(.system(size: 28, weight: .semibold)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.6) } }
}
struct DesktopCard: View {
	let calm: Response?
	var body: some View {
		Card(title: "UI Latency", symbol: "display", note: calm.map(\.short) ?? "from drawing to the screen") {
			Text(calm.map { one($0.middle) + " ms" } ?? "–").font(.system(size: 28, weight: .semibold)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.6)
		}
	}
}

/// A line of a table: the first cell to the left, the others in columns of equal width to the right.
struct Row: View {
	enum Style { case head, group, plain }
	let cells: [String?], style: Style
	var body: some View {
		HStack(spacing: 12) {
			Text(cells[0] ?? "").lineLimit(1).frame(maxWidth: .infinity, alignment: .leading)
			ForEach(1..<cells.count, id: \.self) { n in
				if let text = cells[n] { Text(text).lineLimit(1).monospacedDigit().frame(width: n == cells.count - 1 ? 150 : 100, alignment: .trailing) }
			}
		}
		.font(style == .head ? .caption : style == .group ? .body.weight(.semibold) : .body)
		.foregroundStyle(style == .head ? .secondary : .primary)
		.padding(.horizontal, 14).padding(.vertical, 6)
	}
}
