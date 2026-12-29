// Processor and graphics card at full load together: does the speed stay, how warm do they get, and does the desktop still respond?
import SwiftUI
import PacificApp
import Charts

struct Sustained: View {
	let window: WindowSession<Bench>
	@EnvironmentObject private var bench: Bench
	private struct Dot: Identifiable { let id: String, second: Int, value: Double, who: String }
	private var speeds: [Dot] { bench.kept(\.cpuRate).map { Dot(id: "c\($0.0)", second: $0.0, value: $0.1, who: "Processor") } + bench.kept(\.gpuRate).map { Dot(id: "g\($0.0)", second: $0.0, value: $0.1, who: "Graphics card") } }
	private var warmth: [Dot] { bench.load.flatMap { l in [Dot(id: "c\(l.second ?? 0)", second: l.second ?? 0, value: l.cpuTemp ?? 0, who: "Processor"), Dot(id: "g\(l.second ?? 0)", second: l.second ?? 0, value: l.gpuTemp ?? 0, who: "Graphics card")] }.filter { $0.value > 0 } }

	var body: some View {
		ScrollView {
			VStack(alignment: .leading, spacing: 20) {
				HStack(alignment: .top) {
					Text("All cores and the graphics card work as hard as they can. A computer with good cooling keeps its speed, and its desktop still responds.").foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true).frame(maxWidth: 460, alignment: .leading)
					Spacer()
					if bench.loading > 0 { window.button(.stop).controlSize(.large) }
					else {
						ForEach([1,5,10], id: \.self) { minutes in
							window.button(.duration(minutes)) {
								Text("\(minutes) min").padding(6)
									.background(bench.seconds == minutes*60 ? Color.blue.opacity(0.2) : Color.clear)
							}.buttonStyle(.plain).accessibilityHint(bench.seconds == minutes*60 ? "Selected" : "")
						}
						window.button(.sustain).controlSize(.large)
					}
				}
				if let problem = bench.problem { Label(problem, systemImage: "exclamationmark.triangle").foregroundStyle(.red).accessibilityLabel(bench.failureStatus) }
				if bench.loading > 0 { ProgressView(value: min(1, Double(bench.load.count) / Double(bench.loading))) }
				if bench.load.isEmpty { if bench.loading == 0 { ContentUnavailableView("No load test yet", systemImage: "flame", description: Text("Fans will become louder while it runs.")).frame(maxWidth: .infinity, minHeight: 300) } }
				else {
					HStack(spacing: 12) {
						Card(title: "Processor keeps", symbol: "cpu", note: "of its first speed") { big(bench.left(\.cpuRate).map { one($0) + " %" }) }
						Card(title: "Graphics card keeps", symbol: "bolt", note: "of its first speed") { big(bench.left(\.gpuRate).map { one($0) + " %" }) }
						Card(title: "Warmest", symbol: "thermometer", note: "processor · graphics card") { big(hottest) }
						Card(title: "UI latency under load", symbol: "display", note: bench.loaded.map { l in l.missed.map { "\(one($0)) % dropped · calm: \(bench.calm?.missed.map { one($0) + " %" } ?? "–")" } ?? l.short } ?? "measured after four seconds") { big(bench.loaded.map { one($0.middle) + " ms" }) }
					}
					if bench.loading == 0, let stutter = bench.stutter { Label(stutter, systemImage: "exclamationmark.triangle").fixedSize(horizontal: false, vertical: true) }
					if bench.loading == 0, let hot = bench.hot { Label(hot, systemImage: "exclamationmark.triangle").fixedSize(horizontal: false, vertical: true) }
					Text("Speed, in percent of the first seconds").font(.headline)
					lines(speeds, low: max(0, min(80, (speeds.map(\.value).min() ?? 80) - 5).rounded(.down)), high: 110)
					Text("Temperature, in °C").font(.headline)
					lines(warmth, low: 20, high: max(100, (warmth.map(\.value).max() ?? 0) + 5))
				}
			}
			.padding(24).frame(maxWidth: .infinity, alignment: .leading)
		}
	}
	private var hottest: String { "\(whole(bench.load.compactMap(\.cpuTemp).max() ?? 0))° · \(whole(bench.load.compactMap(\.gpuTemp).max() ?? 0))°" }
	private func big(_ s: String?) -> some View { Text(s ?? "–").font(.system(size: 24, weight: .semibold)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.6) }
	private func lines(_ dots: [Dot], low: Double, high: Double) -> some View {
		Chart(dots) { d in LineMark(x: .value("Second", d.second), y: .value("Value", d.value)).foregroundStyle(by: .value("Part", d.who)) }
			.chartForegroundStyleScale(["Processor": Color.blue, "Graphics card": Color.orange]).chartYScale(domain: low...high).chartXAxisLabel("Seconds").frame(height: 190)
	}
}
