// PacificBench: how fast this computer calculates, creates, draws and responds, and how it compares with others.
// The measuring itself is done by the engine, a program of its own in C++, OpenCL and Vulkan (the folder engine).
import SwiftUI
import AppKit
import PacificApp

@main struct PacificBench: PacificApplication {
    static let identity = AppIdentity("PacificBench", identifier: "local.pacific.Bench",
                                     developer: "User 0101 + Codex / Claude", version: "0.2.0", build: 2)
    static var windowSize: CGSize {
        let screen = NSScreen.main?.frame.size ?? CGSize(width: 1200, height: 900)
        return CGSize(width: max(860, min(1040, screen.width - 24)), height: max(520, min(800, screen.height - 88)))
    }
    static let minimumSize = CGSize(width: 860, height: 520)
    static let allowsNewWindows = false
    static let quitsOnLastClose = true
    static func makeModel() -> Bench { Bench() }
    static func content(_ window: WindowSession<Bench>) -> some View {
        Main(window: window).environmentObject(window.model).frame(minWidth: 860, minHeight: 520)
    }
    static func opened(_ window: WindowSession<Bench>) {
        window.model.session = window
        DispatchQueue.main.asyncAfter(deadline: .now() + 3) { [weak window] in window?.model.next() }
    }
    static func closing(_ window: WindowSession<Bench>) { window.model.shutdown() }
}

extension Bench: @preconcurrency WindowCommands {
    enum Action: Hashable { case run, stop, save, copy, sustain, page(Page), duration(Int) }
    var commands: [AppCommand<Action>] {
        let ready = !busy && !scores.isEmpty
        var actions: [AppCommand<Action>] = [
            .init(.run, date == nil ? "Run Benchmark" : "Run Again", shortcut: "r", enabled: !busy, primary: page != .sustained),
            .init(.stop, "Stop", shortcut: ".", enabled: running || loading > 0),
            .init(.sustain, "Start Sustained Load", enabled: !busy && page == .sustained, primary: page == .sustained),
            .init(.save, "Save Report", shortcut: "s", shifted: true, enabled: ready),
            .init(.copy, "Copy Results", shortcut: "c", shifted: true, enabled: ready)
        ]
        if page == .sustained {
            for minutes in [1,5,10] {
                actions.append(.init(.duration(minutes), "\(minutes) min", enabled: !busy))
            }
        }
        return actions + Page.allCases.enumerated().map { i, item in
            AppCommand(.page(item),item.rawValue,shortcut:Character(String(i+1)),enabled: !busy)
        }
    }
    static func dispatch(_ action: Action, in window: WindowSession<Bench>) {
        let app = window.model
        switch action {
        case .page(let page): app.page = page
        case .duration(let minutes): app.seconds = minutes*60
        case .run: app.page = .results; app.start()
        case .stop: app.stop()
        case .sustain: app.sustain(app.seconds)
        case .save: app.report()
        case .copy: app.copy()
        }
        window.invalidate()
    }
}

enum Page: String, CaseIterable, Identifiable {
    case results = "Results", sustained = "Sustained Load", scenes = "Scenes", compare = "Compare", about = "How It Works"
    var id: String { rawValue }
    var symbol: String { switch self { case .results: "gauge"; case .sustained: "flame"; case .scenes: "photo.on.rectangle"; case .compare: "chart.bar"; case .about: "info.circle" } }
}

struct Main: View {
    @EnvironmentObject private var bench: Bench
    let window: WindowSession<Bench>
    var body: some View {
        NavigationSplitView {
            VStack(alignment: .leading, spacing: 6) {
                ForEach(Page.allCases) { item in
                    window.button(.page(item)) {
                        Label(item.rawValue, systemImage: item.symbol)
                            .frame(maxWidth: .infinity, alignment: .leading).padding(8)
                            .background(bench.page == item ? Color.blue.opacity(0.2) : Color.clear)
                    }.buttonStyle(.plain)
                     .accessibilityHint(bench.page == item ? "Current section" : "")
                }
                Spacer()
            }.padding(10).navigationSplitViewColumnWidth(190)
        } detail: {
            Group {
                switch bench.page {
                case .results: Results(window: window)
                case .sustained: Sustained(window: window)
                case .scenes: Scenes()
                case .compare: Compare()
                case .about: About()
                }
            }
            .navigationTitle(bench.page.rawValue)
        }
    }
}
