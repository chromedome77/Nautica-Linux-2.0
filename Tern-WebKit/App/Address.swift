import Foundation
import Glibc

enum Core {
    enum Command: UInt32 { case typed, link, state, add, background, select, close, reopen, readerTyped, engine, move }
    typealias Call = @convention(c) (UInt32, UInt64, UnsafePointer<CChar>, Int, UnsafeMutablePointer<UInt8>, Int) -> Int
    static let call: Call? = {
        guard let exe = try? FileManager.default.destinationOfSymbolicLink(atPath: "/proc/self/exe") else { return nil }
        let path = URL(fileURLWithPath: exe).deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Frameworks/libtern_core.so")
        guard let handle = dlopen(path.path, RTLD_NOW | RTLD_LOCAL),
              let fn = dlsym(handle, "tern_core_v1") else { return nil }
        return unsafeBitCast(fn, to: Call.self)
    }()
    static func send(_ op: Command, id: UInt64 = 0, text: String = "") -> Data? {
        guard let call, text.utf8.count <= 8192 else { return nil }
        var bytes = [UInt8](repeating: 0, count: 65536)
        let size = text.withCString { call(op.rawValue, id, $0, text.utf8.count, &bytes, 65536) }
        return (1...bytes.count).contains(size) ? Data(bytes.prefix(size)) : nil
    }
    struct State: Decodable {
        let ids: [UInt64], active: Int
    }
    struct Reply: Decodable {
        let state: State, restored: URL?
        init(from decoder: Decoder) throws {
            var values = try decoder.unkeyedContainer()
            state = try values.decode(State.self)
            restored = try values.decodeIfPresent(URL.self)
        }
    }
    @discardableResult static func search(_ template: String) -> Bool { send(.engine, text: template) != nil }
    static func tabs(_ op: Command, id: UInt64 = 0, last: String = "") -> Reply? {
        guard let data = send(op, id: id, text: last.utf8.count <= 8192 ? last : "") else { return nil }
        return try? JSONDecoder().decode(Reply.self, from: data)
    }
}

enum Address {
    static let shortcuts = [
        ("Google", "www.google.com"), ("Gmail", "mail.google.com"), ("Drive", "drive.google.com"),
        ("Docs", "docs.google.com"), ("Maps", "maps.google.com"), ("YouTube", "www.youtube.com")
    ]
    static let readerShortcuts = [
        ("Search", "html.duckduckgo.com/html/"), ("Wiki", "en.wikipedia.org/wiki/Main_Page"),
        ("Swift", "www.swift.org"), ("Rust", "rust-lang.org"), ("IANA", "www.iana.org"), ("MDN", "developer.mozilla.org")
    ]
    static func parse(_ text: String, typed: Bool = true, reader: Bool = false) -> URL? {
        guard let data = Core.send(typed ? (reader ? .readerTyped : .typed) : .link, text: text),
              let string = String(data: data, encoding: .utf8) else { return nil }
        return URL(string: string)
    }
}
