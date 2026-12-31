import Foundation
import Dispatch
/// What the app remembers. UserDefaults here writes nothing unless told to and depends on the bundle, so this is a property list of its own.
@MainActor enum Memory {
    static let file = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Preferences/\(identity("CFBundleIdentifier")).plist")
    private static var kept: [String: Any] = (try? Data(contentsOf: file)).flatMap { try? PropertyListSerialization.propertyList(from: $0, format: nil) as? [String: Any] } ?? [:], waiting = false
    static func number(_ k: String) -> Double? { (kept[k] as? NSNumber)?.doubleValue ?? kept[k] as? Double }
    static func text(_ k: String) -> String? { kept[k] as? String }
    /// Written half a second later, once for a whole turn of the knob, and when the app ends.
    static func keep(_ k: String, _ v: Any) { kept[k] = v; guard !waiting else { return }; waiting = true; DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { MainActor.assumeIsolated { save() } } }
    static func save() { guard waiting else { return }; waiting = false; try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true); try? PropertyListSerialization.data(fromPropertyList: kept, format: .xml, options: 0).write(to: file, options: .atomic) }
}
