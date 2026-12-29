// Bars of published results, with the chip of this computer in colour.
import SwiftUI

struct Compare: View {
	@EnvironmentObject private var bench: Bench
	@State private var what = ProcessInfo.processInfo.environment["PACIFIC_BENCH_LIST"] ?? "Graphics"
	@State private var source = ProcessInfo.processInfo.environment["PACIFIC_BENCH_SOURCE"] ?? "Blender"
	private var choices: [Comparison] { comparisons.filter { $0.what == what } }
	private var shown: Comparison { choices.first { $0.source == source } ?? choices[0] }

	var body: some View {
		let all = shown, chip = what == "Graphics" ? bench.graphics : bench.processor, mine = all.mine(chip), most = all.entries.first?.value ?? 1
		VStack(alignment: .leading, spacing: 14) {
			HStack {
				Picker("Part", selection: $what) { ForEach(["One Core", "All Cores", "Graphics"], id: \.self) { Text($0).tag($0) } }.pickerStyle(.segmented).labelsHidden().frame(width: 280)
				Spacer()
				if choices.count > 1 { Picker("Source", selection: $source) { ForEach(choices.map(\.source), id: \.self) { Text($0).tag($0) } }.pickerStyle(.segmented).labelsHidden().frame(width: 220) }
				else { Text(all.source).foregroundStyle(.secondary) }
			}
			HStack(spacing: 16) {
				Key(color: .accentColor, text: mine == nil ? "This computer’s chip isn’t in this list" : "The chip in this computer")
				Key(color: Family.mac.color, text: "Mac")
				Key(color: Family.pc.color, text: "PC")
				Spacer()
				Text(all.unit).font(.caption).foregroundStyle(.secondary)
			}
			ScrollView {
				VStack(spacing: 5) {
					ForEach(all.entries) { e in Bar(entry: e, part: e.value / most, mine: mine.map { $0.id == e.id } ?? false, against: mine?.value) }
				}
				VStack(alignment: .leading, spacing: 6) {
					Text(all.note).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
					HStack(spacing: 14) { ForEach(all.links, id: \.0) { l in Link(l.0, destination: URL(string: l.1)!).font(.caption) } }
				}
				.frame(maxWidth: .infinity, alignment: .leading).padding(.top, 12)
			}
		}
		.padding(24)
	}
}

extension Family { var color: Color { self == .mac ? .orange.opacity(0.85) : .gray.opacity(0.55) } }

struct Key: View {
	let color: Color, text: String
	var body: some View { HStack(spacing: 6) { RoundedRectangle(cornerRadius: 3).fill(color).frame(width: 12, height: 12); Text(text).font(.caption).foregroundStyle(.secondary) } }
}

struct Bar: View {
	let entry: Other, part: Double, mine: Bool, against: Double?
	var body: some View {
		HStack(spacing: 10) {
			Text(entry.name).lineLimit(1).fontWeight(mine ? .semibold : .regular).frame(width: 230, alignment: .leading)
			GeometryReader { g in
				RoundedRectangle(cornerRadius: 4).fill(mine ? Color.accentColor : entry.family.color).frame(width: max(3, g.size.width * part), height: g.size.height)
			}
			.frame(height: 16)
			Text(whole(entry.value)).monospacedDigit().frame(width: 64, alignment: .trailing)
			Text(difference).monospacedDigit().foregroundStyle(.secondary).frame(width: 56, alignment: .trailing)
		}
		.help(entry.runs.map { "Middle of \($0) results" } ?? "From an article")
	}
	private var difference: String {
		guard let against, !mine else { return "" }
		let p = ((entry.value / against - 1) * 100).rounded()
		return p == 0 ? "same" : (p > 0 ? "+" : "−") + whole(abs(p)) + " %"
	}
}
