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
            throw DeskError("Enter a work email or a workspace address without sign-in details.")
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

    static func workEmail(_ value: String) -> Bool {
        var text = value
        return text.withUTF8 { desk_work_email($0.baseAddress, $0.count) }
    }

    private static func rows(_ output: String, stores: Bool) throws -> [Resource] {
        var text = output, records = [Resource]()
        let ok = text.withUTF8 { bytes in
            withUnsafeMutablePointer(to: &records) { pointer in
                desk_catalog(bytes.baseAddress, bytes.count, stores, { context, id, name, folder in
                    context!.assumingMemoryBound(to: [Resource].self).pointee.append(
                        Resource(id: String(cString: id!), name: String(cString: name!), folder: String(cString: folder!)))
                }, pointer)
            }
        }
        guard ok else { throw DeskError("Couldn’t read this catalog. Try opening Citrix Workspace.") }
        return records
    }

    static func stores(_ output: String) throws -> [String] {
        var seen = Set<String>()
        return try rows(output, stores: true).compactMap {
            guard let url = try? address($0.id), seen.insert(url).inserted else { return nil }
            return url
        }
    }

    static func resources(_ output: String) throws -> [Resource] {
        try rows(output, stores: false).sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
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

    private func command(_ path: String, _ arguments: [String], useWebKit: Bool = true) throws -> (argv: [String], env: [String: String]) {
        let fm = FileManager.default
        guard fm.isExecutableFile(atPath: path) else { throw DeskError("Citrix Workspace is missing. Check the Linux installation.") }
        var env = ProcessInfo.processInfo.environment
        for key in ["PACIFIC_APP_ID", "PACIFIC_APP_NAME", "PACIFIC_SOURCE", "GIO_LAUNCHED_DESKTOP_FILE", "GIO_LAUNCHED_DESKTOP_FILE_PID"] {
            env.removeValue(forKey: key)
        }
        env["ICAROOT"] = root
        let local = home + "/.local/opt/citrix-webkit-4.1/usr/lib"
        let helper = "/webkit2gtk-4.1/WebKitWebProcess"
        // Present WebKit's helper programs at their expected locations only for Citrix.
        if useWebKit && !fm.isExecutableFile(atPath: "/usr/lib" + helper) && fm.isExecutableFile(atPath: local + helper) {
            return (["/usr/bin/bwrap", "--dev-bind", "/", "/", "--overlay-src", "/usr/lib", "--overlay-src", local,
                     "--ro-overlay", "/usr/lib", "--", path] + arguments, env)
        }
        return ([path] + arguments, env)
    }

    private func process(_ path: String, _ arguments: [String], useWebKit: Bool = true) throws -> Process {
        let (argv, env) = try command(path, arguments, useWebKit: useWebKit)
        let task = Process()
        task.executableURL = URL(fileURLWithPath: argv[0])
        task.arguments = Array(argv.dropFirst())
        task.environment = env
        task.standardInput = FileHandle.nullDevice
        task.standardOutput = FileHandle.nullDevice
        task.standardError = FileHandle.nullDevice
        return task
    }

    func workspace() throws -> Process {
        try process(home + "/.local/bin/citrix-workspace", [], useWebKit: false)
    }

    var downloads: URL {
        let native = ProcessInfo.processInfo.environment["PACIFIC_NATIVE_PANEL"] == "1"
        return URL(fileURLWithPath: home + (native ? "/.local/share/pacific-native" : "") + "/Downloads", isDirectory: true)
    }

    func ica(_ url: URL) throws -> Process {
        guard url.isFileURL, url.pathExtension.lowercased() == "ica",
              (try? url.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true,
              FileManager.default.isReadableFile(atPath: url.path) else {
            throw DeskError("Choose a readable .ica file downloaded from your organization.")
        }
        return try process(root + "/wfica", [url.path])
    }

    func query(_ request: Request, timeoutMS: Int32? = nil) throws -> String {
        let (args, environment) = try command(root + "/util/storebrowse", request.arguments)
        let env = environment.map { "\($0.key)=\($0.value)" }
        let timeout = timeoutMS ?? (request == .stores ? 12_000 : 240_000)
        var output = Data()
        let status = try withVector(args) { argv in
            try withVector(env) { envp in
                withUnsafeMutablePointer(to: &output) { pointer in
                    desk_run(argv, envp, timeout, { Task.isCancelled }, { context, buffer, size in
                        context!.assumingMemoryBound(to: Data.self).pointee.append(buffer!, count: size)
                    }, pointer)
                }
            }
        }
        switch Int(status) {
        case 0:
            guard let text = String(data: output, encoding: .utf8) else {
                throw DeskError("Couldn’t read the Citrix response. Try opening Citrix Workspace.")
            }
            return text
        case DeskCancelled: throw CancellationError()
        case DeskTimeout: throw DeskError("Citrix didn’t respond in time. Try again or open Citrix Workspace.")
        case DeskTooLarge: throw DeskError("This catalog is too large. Open it in Citrix Workspace.")
        case DeskRead: throw DeskError("Can’t read the Citrix response.")
        case DeskSpawn: throw DeskError("Couldn’t start Citrix. Check your installation.")
        default: throw request.error(status)
        }
    }
}

private func withVector<T>(_ strings: [String], _ body: (UnsafePointer<UnsafeMutablePointer<CChar>?>) throws -> T) throws -> T {
    var vector = [UnsafeMutablePointer<CChar>?]()
    defer { vector.forEach { free($0) } }
    for string in strings {
        guard !string.utf8.contains(0), let s = strdup(string) else { throw DeskError("Invalid Citrix command.") }
        vector.append(s)
    }
    vector.append(nil)
    return try vector.withUnsafeBufferPointer { try body($0.baseAddress!) }
}
