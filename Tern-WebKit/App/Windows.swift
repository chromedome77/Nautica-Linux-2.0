import Foundation
import PacificWeb

enum Windows {
    static let number = 2
    static let checking = "Checking Windows 11 support in Wine…"
    static func probe(_ tool: URL) -> (WebIdentity, Int)? {
        let resource = tool.deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Resources/Windows.js")
        guard let script = try? String(contentsOf: resource, encoding: .utf8), !script.isEmpty else { return nil }
        let job = Process(), output = Pipe()
        job.executableURL = tool
        job.currentDirectoryURL = URL(fileURLWithPath: "/")
        job.environment = ["PATH": "/usr/bin", "LANG": "C"]
        job.standardInput = FileHandle.nullDevice
        job.standardOutput = output
        job.standardError = FileHandle.nullDevice
        do { try job.run() } catch { return nil }
        let line = String(decoding: output.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        job.waitUntilExit()
        guard job.terminationStatus == 0, line.hasPrefix("10.0."), line.hasSuffix(" AMD64\n"),
              let build = Int(line.dropFirst(5).dropLast(7)), build >= 22000 else { return nil }
        // Windows 11 still uses NT 10.0. The Windows 11 platform hint starts at 13.
        return (WebIdentity(number: number,
            agent: "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/605.1.15 (KHTML, like Gecko) Tern/2.1.0 Safari/605.1.15",
            script: script), build)
    }
}

extension Browser {
    func identity(_ tab: Tab, _ url: URL?) -> Int {
        if tab.windows { return Windows.number }
        return tab.space == nil && library.phone(url) ? 1 : 0
    }

    var windowsTitle: String {
        checkingWine ? "Checking Wine…" : current.windows ? "Turn Off Windows 11 for This Tab" : "Use Windows 11 in This Tab (Wine)"
    }

    func toggleWindows() {
        guard engineIssue == nil, !reading, collection == nil, !checkingWine else { return }
        let tab = current
        if wineBuild != nil {
            tab.windows.toggle()
            if let url = tab.address { visit(url) } else { refresh() }
            return
        }
        checkingWine = true
        let original = tab.address
        let tool = URL(fileURLWithPath: Bundle.main.bundlePath + "/Contents/Linux/tern-windows")
        say(Windows.checking)
        Task { [weak tab] in
            let result = await Task.detached { Windows.probe(tool) }.value
            checkingWine = false
            if let result { WebEngine.add(result.0); wineBuild = result.1 }
            guard let tab, tab.address == original, tab.notice == Windows.checking else { refresh(); return }
            tab.notice = nil
            guard tab === current, !reading, collection == nil else { refresh(); return }
            guard wineBuild != nil else { return say("Wine couldn’t start a Windows 11 profile. Check Wine and free space, then try again. This tab is unchanged.") }
            toggleWindows()
        }
    }
}
