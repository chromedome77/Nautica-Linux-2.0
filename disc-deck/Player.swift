import Foundation
/// What every device does, without any drawing: tracks, keys and what is played.
@MainActor final class Player {
    enum Order: String, CaseIterable { case all = "REPEAT ALL", one = "REPEAT 1", shuffle = "SHUFFLE" }
    enum Show: CaseIterable { case track, elapsed, remaining, title }
    private let deck = deckCreate()!
    private(set) var tracks: [URL] = [], lengths: [URL: Double] = [:], index = 0, note = "", noteUntil = 0.0
    var order = Order.all, show = Show.track, on = true, wantsPlay = false
    let machine: Machine
    /// Where to begin when nothing is playing.
    private var cue = 0.0
    var volume: Float = 0.6 { didSet { volume = min(1, max(0, volume)); deckVolume(deck, volume); Memory.keep("volume", Double(volume)) } }
    init(_ m: Machine) { machine = m; if let v = Memory.number("volume") { volume = Float(min(1, max(0, v))) }; deckVolume(deck, volume) }
    static let kinds: Set<String> = ["mp3", "flac", "m4a", "aac", "ogg", "oga", "opus", "wav", "aif", "aiff", "wma"]
    static func music(in urls: [URL]) -> [URL] {
        urls.flatMap { u -> [URL] in var folder: ObjCBool = false; guard FileManager.default.fileExists(atPath: u.path, isDirectory: &folder) else { return [] }
            return (folder.boolValue ? (try? FileManager.default.contentsOfDirectory(at: u, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles])) ?? [] : [u]).filter { kinds.contains($0.pathExtension.lowercased()) } }
            .sorted { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending }
    }
    var state: Int32 { deckState(deck) }
    var playing: Bool { state == 1 }
    var time: Double { state == 0 || state >= 4 ? cue : deckTime(deck) }
    var level: Float { deckLevel(deck) }
    var length: Double { tracks.indices.contains(index) ? lengths[tracks[index]] ?? 0 : 0 }
    var noted: Bool { noteUntil > ProcessInfo.processInfo.systemUptime }
    var moving: Bool { machine.moving || playing || wantsPlay || noted }
    func tell(_ s: String) { note = s; noteUntil = ProcessInfo.processInfo.systemUptime + 1.6 }
    func insert(_ urls: [URL]) { let found = Player.music(in: urls); guard !found.isEmpty else { tell("NO MUSIC FOUND"); return }; stop(); cue = 0; tracks = found; index = 0; tell("\(found.count) TRACK" + (found.count == 1 ? "" : "S")); measure() }
    private func measure() { for u in tracks where lengths[u] == nil { Task.detached { let p = Process(), out = Pipe(); p.executableURL = URL(fileURLWithPath: "/usr/bin/ffprobe"); p.arguments = ["-v", "error", "-show_entries", "format=duration", "-of", "csv=p=0", "file:" + u.path]; p.standardOutput = out; p.standardError = FileHandle.nullDevice
        guard (try? p.run()) != nil else { return }; let d = out.fileHandleForReading.readDataToEndOfFile(); p.waitUntilExit(); if let s = Double(String(decoding: d, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)) { await MainActor.run { self.lengths[u] = s } } } } }
    private func start(_ from: Double = 0) { guard tracks.indices.contains(index) else { return }; cue = 0; deckPlay(deck, tracks[index].path, from) }
    /// Goes to a place without changing whether it plays.
    func go(_ i: Int, _ t: Double) { let ran = playing; deckStop(deck); index = i; cue = t; if ran { start(t) } }
    func play() { guard on else { return }; if tracks.isEmpty { tell(machine.keepsPlace ? "NO MUSIC" : "NO DISC"); return }; if playing { deckPause(deck, 1); return }; if state == 2 { deckPause(deck, 0); return }; machine.load(); wantsPlay = true }
    func stop() { wantsPlay = false; cue = machine.keepsPlace ? time : 0; deckStop(deck) }
    func skip(_ by: Int) { guard on, !tracks.isEmpty else { return }; let ran = playing || state == 2
        if by < 0, time > 3, ran { start(); return }
        index = order == .shuffle && tracks.count > 1 ? (index + Int.random(in: 1..<tracks.count)) % tracks.count : (index + by + tracks.count) % tracks.count; cue = 0; if ran { start() } }
    func power() { on.toggle(); if !on { stop() } else { tell("HELLO") } }
    func press(_ part: String) { switch part { case "standby": power(); case _ where !on: break; case "play": play(); case "stop": stop(); case "previous": skip(-1); case "next": skip(1)
        case "display": show = Show.allCases[(Show.allCases.firstIndex(of: show)! + 1) % Show.allCases.count]
        case "function": order = Order.allCases[(Order.allCases.firstIndex(of: order)! + 1) % Order.allCases.count]; tell(order.rawValue); default: break } }
    func advance(_ dt: Double) {
        if wantsPlay, machine.loaded { wantsPlay = false; start(cue) }
        if state == 3 { if order == .one { start() } else { let last = index == tracks.count - 1 && machine.keepsPlace && order == .all && tracks.count > 1; skip(1); if last { tell("SIDE A") }; if !playing { start() } } }
        if state >= 4 { let why = state == 4 ? "CAN'T READ" : "NO SOUND"; deckStop(deck); tell(why) }
        machine.advance(dt, self)
    }
    static func clock(_ s: Double) -> String { let n = Int(max(0, s)); return String(format: "%02d:%02d", n / 60, n % 60) }
    var line: String { guard on else { return "" }; if noted { return note }; if tracks.isEmpty { return "NO DISC" }
        switch show { case .track: return String(format: "TRACK %02d/%02d", index + 1, tracks.count); case .elapsed: return Player.clock(time); case .remaining: return "-" + Player.clock(length - time); case .title: return String(tracks[index].deletingPathExtension().lastPathComponent.uppercased().prefix(24)) } }
    var bar: String { guard on, length > 0 else { return "" }; return String(repeating: "▮", count: min(15, max(0, Int((time / length * 15).rounded())))) }
}
