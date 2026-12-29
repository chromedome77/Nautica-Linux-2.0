import Foundation
import Glibc

struct DeskError: Error, Equatable {
    let message: String
    init(_ message: String) { self.message = message }
}

struct Resource: Identifiable, Equatable {
    let id: String
    let name: String
    let folder: String
    func matches(_ text: String) -> Bool {
        text.isEmpty || name.localizedCaseInsensitiveContains(text) || folder.localizedCaseInsensitiveContains(text)
    }
}

enum Catalog {
    // Only an HTTPS origin may be offered as the saved portal. Never persist a sign-in
    // redirect, connection ticket, account name or query string.
    static func origin(_ value: String) -> String? {
        guard let accepted = try? address(value), let url = URLComponents(string: accepted),
              url.path.isEmpty || url.path == "/", let host = url.host, url.port == nil,
              host.range(of: #"^[a-zA-Z0-9][a-zA-Z0-9.-]*\.[a-zA-Z]{2,}$"#, options: .regularExpression) != nil else { return nil }
        return "https://" + host.lowercased()
    }

    static func isParentSite(_ entry: String, gateway: String?) -> Bool {
        guard let gateway, let origin = origin(entry), let host = URL(string: origin)?.host else { return false }
        return gateway == "https://remote." + host
    }

    static func address(_ text: String) throws -> String {
        let input = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if input.contains("@") {
            throw DeskError("For email setup, choose “Use work email” below.")
        }
        let full = input.contains("://") ? input : "https://" + input
        guard !input.isEmpty, full.count < 2048, !input.contains("\\"),
              input.rangeOfCharacter(from: .whitespacesAndNewlines.union(.controlCharacters)) == nil,
              let parts = URLComponents(string: full), parts.scheme?.lowercased() == "https",
              let host = parts.host, !host.isEmpty, !host.hasPrefix("-"),
              !host.contains(".."), host.contains(".") || host.contains(":"),
              parts.user == nil, parts.password == nil, parts.fragment == nil, parts.query == nil,
              (1...65535).contains(parts.port ?? 443), let url = parts.url else {
            throw DeskError("Enter a workspace address such as work.example.com.")
        }
        return url.absoluteString
    }

    // Storebrowse emits one record per line. Keep the exact discovery URL, including its path.
    static func stores(_ output: String) -> [String] {
        var seen = Set<String>()
        return output.components(separatedBy: .newlines).compactMap { line in
            let separators = CharacterSet.whitespaces.union(CharacterSet(charactersIn: "'\""))
            guard let token = line.components(separatedBy: separators).first(where: {
                $0.lowercased().hasPrefix("https://")
            }), let url = try? address(token), seen.insert(url).inserted else { return nil }
            return url
        }
    }

    static func fields(_ line: String) -> [String] {
        let s = line.trimmingCharacters(in: .whitespaces)
        if s.contains("\t") {
            return s.components(separatedBy: "\t").map { field in
                var f = field.trimmingCharacters(in: .whitespaces)
                if f.count > 1 && (f.first == "'" || f.first == "\"") && f.last == f.first {
                    f = String(f.dropFirst().dropLast())
                }
                return f
            }
        }
        guard let quote = s.first, quote == "'" || quote == "\"" else { return [] }
        var result: [String] = []
        var rest = s[...]
        while rest.first == quote {
            rest = rest.dropFirst()
            guard let end = rest.indices.first(where: { i in
                guard rest[i] == quote else { return false }
                let next = rest.index(after: i)
                return next == rest.endIndex || rest[next].isWhitespace
            }) else { break }
            result.append(String(rest[..<end]))
            rest = rest[rest.index(after: end)...].drop(while: \.isWhitespace)
        }
        return result
    }

    static func resources(_ output: String) throws -> [Resource] {
        var seen = Set<String>()
        let items: [Resource] = output.components(separatedBy: .newlines).compactMap {
            let f = fields($0)
            guard f.count >= 2, !f[0].isEmpty, !f[0].contains("\0"),
                  seen.insert(f[0]).inserted else { return nil }
            let folder = f.count > 2 ? f[2].trimmingCharacters(in: CharacterSet(charactersIn: "\\/")) : ""
            return Resource(id: f[0], name: f[1].isEmpty ? f[0] : f[1], folder: folder)
        }
        if items.isEmpty && !output.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            throw DeskError("Couldn’t read this catalog. Try opening Citrix Workspace.")
        }
        return items.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }
}

enum Request: Equatable {
    case stores, add(String), browse(String), launch(String, String)
    var arguments: [String] {
        switch self {
        case .stores: return ["-l"]
        case let .add(url): return ["-a", url]
        case let .browse(url): return ["-E", url]
        case let .launch(id, url): return ["-L", id, url]
        }
    }
    func error(_ status: Int32) -> DeskError {
        switch status {
        case 150: return DeskError("Citrix doesn’t trust the server certificate. Contact IT.")
        case 235, 237: return DeskError("Citrix couldn’t add this address. Try browser sign-in or check the gateway with IT.")
        case 238: return DeskError("Citrix requires a password change. Open Citrix Workspace.")
        case 247: return DeskError("This item isn’t available. Refresh the list and try again.")
        case 249: return DeskError("Can’t load the catalog. Check your sign-in and network.")
        case 37: return DeskError("Citrix couldn’t load a required library.")
        default:
            if self == .stores { return DeskError("Couldn’t read workspaces. Try Refresh or open Citrix Workspace.") }
            return DeskError("Citrix couldn’t finish the request (code \(status)). Try again.")
        }
    }
}

struct Client {
    let home: String
    init(home: String = ProcessInfo.processInfo.environment["HOME"] ?? NSHomeDirectory()) { self.home = home }
    var root: String { home + "/ICAClient/linuxx64" }
    var gateway: String? {
        let file = home + "/.config/citrix-desk/gateway"
        guard let raw = try? String(contentsOfFile: file, encoding: .utf8),
              raw.lowercased().hasPrefix("https://") else { return nil }
        return Catalog.origin(raw)
    }

    func openPortal(_ url: String) throws {
        guard let gateway, gateway == Catalog.origin(url) else {
            throw DeskError("Check the saved gateway address.")
        }
        let task = try process("/usr/bin/firefox", ["--new-tab", gateway], useWebKit: false)
        try task.run()
    }

    func process(_ path: String, _ arguments: [String], useWebKit: Bool = true) throws -> Process {
        let fm = FileManager.default
        guard fm.isExecutableFile(atPath: path) else { throw DeskError("Citrix Workspace is missing. Check the Linux installation.") }
        var env = ProcessInfo.processInfo.environment
        for key in ["PACIFIC_APP_ID", "PACIFIC_APP_NAME", "PACIFIC_SOURCE", "GIO_LAUNCHED_DESKTOP_FILE", "GIO_LAUNCHED_DESKTOP_FILE_PID"] {
            env.removeValue(forKey: key)
        }
        env["ICAROOT"] = root
        let local = home + "/.local/opt/citrix-webkit-4.1/usr/lib"
        let helper = "/webkit2gtk-4.1/WebKitWebProcess"
        let task = Process()
        // Present WebKit's helper programs at their expected locations only for Citrix.
        if useWebKit && !fm.isExecutableFile(atPath: "/usr/lib" + helper) && fm.isExecutableFile(atPath: local + helper) {
            task.executableURL = URL(fileURLWithPath: "/usr/bin/bwrap")
            task.arguments = ["--dev-bind", "/", "/", "--overlay-src", "/usr/lib", "--overlay-src", local,
                              "--ro-overlay", "/usr/lib", "--", path] + arguments
        } else {
            task.executableURL = URL(fileURLWithPath: path)
            task.arguments = arguments
        }
        task.environment = env
        task.standardInput = FileHandle.nullDevice
        task.standardOutput = FileHandle.nullDevice
        task.standardError = FileHandle.nullDevice
        return task
    }

    func workspace() throws -> Process {
        try process(home + "/.local/bin/citrix-workspace", [], useWebKit: false)
    }

    func ica(_ url: URL) throws -> Process {
        guard url.isFileURL, url.pathExtension.lowercased() == "ica",
              (try? url.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true,
              FileManager.default.isReadableFile(atPath: url.path) else {
            throw DeskError("Choose a readable .ica file downloaded from your organization.")
        }
        return try process(root + "/wfica", [url.path])
    }

    func query(_ request: Request, cancelled: @escaping () -> Bool = { false }) throws -> String {
        let task = try process(root + "/util/storebrowse", request.arguments)
        let pipe = Pipe()
        task.standardOutput = pipe
        let reader = pipe.fileHandleForReading
        let fd = reader.fileDescriptor
        guard fcntl(fd, F_SETFL, O_NONBLOCK) == 0 else { throw DeskError("Can’t read the Citrix response.") }
        try task.run()
        var bytes = Data(), buffer = [UInt8](repeating: 0, count: 16384)
        let deadline = ProcessInfo.processInfo.systemUptime + (request == .stores ? 12 : 240)
        // Some Citrix helpers inherit stdout. Stop at the command's exit without waiting for all helpers.
        while true {
            let running = task.isRunning
            let count = read(fd, &buffer, buffer.count)
            if count > 0 { bytes.append(contentsOf: buffer.prefix(count)) }
            if !running && count <= 0 { break }
            if cancelled() || ProcessInfo.processInfo.systemUptime > deadline || bytes.count > 16_777_216 {
                if task.isRunning { task.terminate() }
                throw DeskError("Citrix didn’t respond in time. Try again or open Citrix Workspace.")
            }
            if count <= 0 { Thread.sleep(forTimeInterval: 0.04) }
        }
        guard task.terminationStatus == 0 else { throw request.error(task.terminationStatus) }
        return String(decoding: bytes, as: UTF8.self)
    }
}
