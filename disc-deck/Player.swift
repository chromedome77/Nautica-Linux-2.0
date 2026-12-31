import Foundation
/// What every device does, without any drawing: tracks, keys and what is played.
@MainActor final class Player {
    enum Order: String, CaseIterable { case all = "REPEAT ALL", one = "REPEAT 1", shuffle = "SHUFFLE" }
    enum Show: CaseIterable { case track, elapsed, remaining, title }
    private let deck = deckCreate()!
    private(set) var tracks: [URL] = [], lengths: [URL: Double] = [:], index = 0, note = "", noteUntil = 0.0
    var order = Order.all, show = Show.track, on = true, wantsPlay = false
    let machine: Machine, shelf = Shelf()
    /// Where to begin when nothing is playing.
    private var cue = 0.0
    /// What the amplifier does to the sound.
    var sound = Sound() { didSet { deckSound(deck, sound) } }
    /// The loudness of `count` bands and of both sides, in dB, as heard now. Nil when nothing plays.
    func scope(_ count: Int) -> (bands: [Float], left: Float, right: Float)? { var b = [Float](repeating: 0, count: count), s: [Float] = [0, 0]; return deckScope(deck, &b, Int32(count), &s) == 0 ? nil : (b, s[0], s[1]) }
    var volume: Float = 0.6 { didSet { volume = min(1, max(0, volume)); deckVolume(deck, volume); Memory.keep("volume", Double(volume)) } }
    init(_ m: Machine) { machine = m; if let v = Memory.number("volume") { volume = Float(min(1, max(0, v))) }; deckVolume(deck, volume) }
    nonisolated static let kinds: Set<String> = ["mp3", "flac", "m4a", "aac", "ogg", "oga", "opus", "wav", "aif", "aiff", "wma"]
    nonisolated static func music(in urls: [URL]) -> [URL] {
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
    /// Takes a list as it is and stands at one of its tracks.
    func load(_ found: [URL], at i: Int = 0) { guard !found.isEmpty else { tell("NO MUSIC FOUND"); return }; stop(); cue = 0; tracks = found; index = min(max(0, i), found.count - 1); tell("\(found.count) TRACK" + (found.count == 1 ? "" : "S")); measure() }
    /// The list changed under the track that is playing. If the track left the list, the next one is ready in its place.
    func replace(_ list: [URL]) { let now = tracks.indices.contains(index) ? tracks[index].path : ""; if let i = list.firstIndex(where: { $0.path == now }) { tracks = list; index = i } else { deckStop(deck); cue = 0; wantsPlay = false; tracks = list; index = min(index, max(0, list.count - 1)) }; measure() }
    private func measure() { for u in tracks where lengths[u] == nil { Task.detached { let p = Process(), out = Pipe(); p.executableURL = URL(fileURLWithPath: "/usr/bin/ffprobe"); p.arguments = ["-v", "error", "-show_entries", "format=duration", "-of", "csv=p=0", "file:" + u.path]; p.standardOutput = out; p.standardError = FileHandle.nullDevice
        guard (try? p.run()) != nil else { return }; let d = out.fileHandleForReading.readDataToEndOfFile(); p.waitUntilExit(); if let s = Double(String(decoding: d, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)) { await MainActor.run { self.lengths[u] = s } } } } }
    private func start(_ from: Double = 0) { guard tracks.indices.contains(index) else { return }; cue = 0; deckPlay(deck, tracks[index].path, from) }
    /// Goes to a place without changing whether it plays.
    func go(_ i: Int, _ t: Double) { let ran = playing; deckStop(deck); index = i; cue = t; if ran { start(t) } }
    var paused: Bool { state == 2 }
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
        if state == 3 { if order == .one { start() } else if machine.stopsAtEnd, index == tracks.count - 1 { deckStop(deck); index = 0; cue = 0; tell("AUTO STOP") } else { let last = index == tracks.count - 1 && machine.keepsPlace && order == .all && tracks.count > 1; skip(1); if last { tell("SIDE A") }; if !playing { start() } } }
        if state >= 4 { let why = state == 4 ? "CAN'T READ" : "NO SOUND"; deckStop(deck); tell(why) }
        machine.advance(dt, self)
    }
    static func clock(_ s: Double) -> String { let n = Int(max(0, s)); return String(format: "%02d:%02d", n / 60, n % 60) }
    var line: String { guard on else { return "" }; if noted { return note }; if tracks.isEmpty { return "NO DISC" }
        switch show { case .track: return String(format: "TRACK %02d/%02d", index + 1, tracks.count); case .elapsed: return Player.clock(time); case .remaining: return "-" + Player.clock(length - time); case .title: return String(tracks[index].deletingPathExtension().lastPathComponent.uppercased().prefix(24)) } }
    var bar: String { guard on, length > 0 else { return "" }; return String(repeating: "▮", count: min(15, max(0, Int((time / length * 15).rounded())))) }
}
