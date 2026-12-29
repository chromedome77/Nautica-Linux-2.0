// The window of Pacific Adaptive Engine. It only shows what the engine says and passes on what the user chooses. The work is done by the
// service (the folder Engine), which goes on when this window is closed.
import SwiftUI
import AppKit

@main struct AdaptiveApp: App {
	@StateObject private var engine = EngineLink()
	var body: some Scene {
		Window("Adaptive Engine", id: "main") { Group {
                if EngineLink.isolated {
                    VStack(spacing:14) {
                        Image(systemName:"lock.fill").font(.system(size:42)).foregroundStyle(.blue)
                        Text("Engine status is private").font(.title2)
                        Text("This window cannot reach your account’s background service.").foregroundStyle(.secondary)
                        Text("Review Adaptive Engine in Settings → General → Applications.").foregroundStyle(.secondary)
                        Text("Account access includes your files and services until logout.").font(.caption)
                    }.frame(maxWidth:.infinity,maxHeight:.infinity)
                } else { Main().environmentObject(engine) }
            }.frame(minWidth:820,minHeight:520) }
			.defaultSize(width: 1000, height: 760)
			.commands {
				CommandGroup(replacing: .appInfo) {
                    Button("About Adaptive Engine") {
                        NSApp.orderFrontStandardAboutPanel(options: [.applicationName:"Adaptive Engine", .applicationVersion:"0.2 (build 2)", .init(rawValue:"Copyright"):"User 0101 + Codex / Claude"])
                    }
                }
                CommandMenu("Engine") {
					Button(engine.on ? "Turn Off" : "Turn On") { engine.turn(!engine.on) }.disabled(engine.working || EngineLink.isolated)
					Divider()
					Button("Take Back All Changes") { engine.ask("undo") }.keyboardShortcut("z", modifiers: [.command, .shift]).disabled(!engine.on)
					Button("Measure Speed") { engine.ask("baseline") }.disabled(!engine.on || engine.doing)
					Button("Measure Pictures") { engine.pictures() }.keyboardShortcut("r").disabled(EngineLink.isolated)
				}
			}
	}
}

enum Page: String, CaseIterable, Identifiable {
	case overview = "Overview", changes = "Improvements", memory = "Memory", speed = "Speed", history = "History", computer = "This Computer"
	var id: String { rawValue }
	var symbol: String { switch self { case .overview: "gauge"; case .changes: "wand.and.stars"; case .memory: "memorychip"; case .speed: "speedometer"; case .history: "clock"; case .computer: "desktopcomputer" } }
}

/// It doesn't watch the engine itself. Otherwise each new reading would build the sidebar anew, and a click that is just being made would be lost.
struct Main: View {
	@State private var page: Page? = Page(rawValue: ProcessInfo.processInfo.environment["PACIFIC_ADAPTIVE_PAGE"] ?? "") ?? .overview
	var body: some View {
		NavigationSplitView {
			List(Page.allCases, selection: $page) { Label($0.rawValue, systemImage: $0.symbol).tag($0) }.navigationSplitViewColumnWidth(190)
		} detail: { Detail(page: page ?? .overview).navigationTitle((page ?? .overview).rawValue) }
	}
}
struct Detail: View {
	@EnvironmentObject private var engine: EngineLink
	let page: Page
	var body: some View {
		ScrollView {
			VStack(alignment: .leading, spacing: 20) {
				if !engine.on { Off() }
				if let p = engine.problem { Label(p, systemImage: "exclamationmark.triangle").foregroundStyle(.red).fixedSize(horizontal: false, vertical: true) }
				if engine.doing { HStack(spacing: 8) { ProgressView().controlSize(.small); Text(engine.state.doing + "…").foregroundStyle(.secondary) } }
				switch page {
				case .overview: Overview()
				case .changes: Improvements()
				case .memory: Memory()
				case .speed: Speed()
				case .history: History()
				case .computer: Computer()
				}
			}
			.padding(24).frame(maxWidth: .infinity, alignment: .leading)
		}
	}
}

struct Off: View {
	@EnvironmentObject private var engine: EngineLink
	var body: some View {
		HStack(alignment: .top, spacing: 14) {
			Image(systemName: "power").font(.system(size: 22)).foregroundStyle(.secondary)
			VStack(alignment: .leading, spacing: 4) {
				Text("The engine is off").font(.headline)
				Text("When it is on, it watches this computer in the background, also after you close this window and at each login. It starts with “Observation Only” and changes nothing until you choose another mode.").foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
			}
			Spacer()
			Button(action:{ engine.turn(true) }) {
                Text("Turn On").font(.headline).foregroundColor(.white).padding(.horizontal,16).padding(.vertical,8).background(Color.blue).cornerRadius(8)
            }.buttonStyle(.plain).disabled(engine.working || EngineLink.isolated)
		}
		.padding(16).background(Color.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 12))
	}
}

/// A box with a title, a large value and a note.
struct Card: View {
	let title: String, symbol: String, value: String, note: String
	var body: some View {
		VStack(alignment: .leading, spacing: 6) {
			Label(title, systemImage: symbol).font(.system(size: 12)).foregroundStyle(.secondary)
			Text(value).font(.system(size: 24, weight: .semibold)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.6)
			Text(note).font(.system(size: 10)).foregroundStyle(.secondary).lineLimit(1)
		}
		.padding(14).frame(maxWidth: .infinity, alignment: .leading).background(Color.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 12))
	}
}
/// Rows in a box, with lines between them.
struct Rows<Item: Identifiable, Row: View>: View {
	let items: [Item]; @ViewBuilder let row: (Item) -> Row
	var body: some View {
		VStack(spacing: 0) {
			ForEach(Array(items.enumerated()), id: \.element.id) { n, i in
				if n > 0 { Divider() }
				row(i).padding(.horizontal, 14).padding(.vertical, 10).frame(maxWidth: .infinity, alignment: .leading)
			}
		}
		.background(Color.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 12))
	}
}
struct Quiet: View { let text: String; init(_ t: String) { text = t }; var body: some View { Text(text).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true) } }

func whole(_ v: Double) -> String { v.formatted(.number.precision(.fractionLength(0))) }
func one(_ v: Double) -> String { v.formatted(.number.precision(.fractionLength(1))) }
func size(_ b: Double) -> String { b >= 1e9 ? one(b / 1e9) + " GB" : b >= 1e6 ? whole(b / 1e6) + " MB" : whole(b / 1e3) + " KB" }
func time(_ t: Double) -> String { Date(timeIntervalSince1970: t).formatted(date: .abbreviated, time: .shortened) }
func middle(_ v: [Double]) -> Double { let s = v.sorted(), n = s.count; return n == 0 ? 0 : n % 2 == 1 ? s[n / 2] : (s[n / 2 - 1] + s[n / 2]) / 2 }
