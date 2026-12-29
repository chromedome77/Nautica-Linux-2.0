import Foundation
import Glibc

typealias JSON = [String: Any]
typealias Reply = (JSON?, String?) -> Void

/// One app server per client window. The program owns the pipes, never a listening port.
/// Protocol callbacks run on the main queue. Pipe I/O runs in the background.
final class AppServer {
    private let input = Pipe(), output = Pipe()
    private let child = Process()
    private let writer = DispatchQueue(label: "pacific.codex.writer")
    private var sequence = 0
    private var replies = [Int: Reply]()
    private var closed = false
    var event: ((String, JSON, Any?) -> Void)?
    var disconnected: ((String) -> Void)?

    func start() throws {
        let fm = FileManager.default
        let home = fm.homeDirectoryForCurrentUser
        let runtime = home.appendingPathComponent(".local/lib/pacific-native/runtime").resolvingSymlinksInPath()
        let executable = runtime.appendingPathComponent("bin/codex")
        var env = ProcessInfo.processInfo.environment
        let installed = fm.isExecutableFile(atPath: executable.path)
        child.executableURL = installed ? executable : URL(fileURLWithPath: "/usr/bin/codex")
        if installed {
            env["PACIFIC_RUNTIME"] = runtime.path
            env["PATH"] = runtime.path + "/bin:" + (env["PATH"] ?? "/usr/local/bin:/usr/bin")
            env["LD_LIBRARY_PATH"] = runtime.path + "/lib"
            env["GIT_EXEC_PATH"] = runtime.path + "/git-core"
            env["SSL_CERT_FILE"] = runtime.path + "/etc/ca-bundle.crt"
        }
        child.arguments = ["app-server", "--stdio"]
        child.environment = env
        child.currentDirectoryURL = home
        child.standardInput = input
        child.standardOutput = output
        child.standardError = FileHandle.nullDevice
        try child.run()
        let stream = output.fileHandleForReading
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            var bytes = Data()
            var cursor = 0
            while true {
                let chunk = stream.availableData
                if chunk.isEmpty { break }
                bytes.append(chunk)
                while let end = bytes[cursor...].firstIndex(of: 10) {
                    let line = bytes[bytes.startIndex..<end]
                    guard let packet = try? JSONSerialization.jsonObject(with: line) as? JSON else {
                        DispatchQueue.main.async { [weak self] in self?.fail("Invalid app-server message.") }
                        return
                    }
                    DispatchQueue.main.async { [weak self] in self?.receive(packet) }
                    bytes.removeSubrange(...end)
                    cursor = bytes.startIndex
                }
                cursor = bytes.endIndex
                if bytes.count > 64 * 1024 * 1024 {
                    DispatchQueue.main.async { [weak self] in self?.fail("This conversation is too large to load.") }
                    return
                }
            }
            DispatchQueue.main.async { [weak self] in self?.fail("Codex disconnected. Reconnect to continue.") }
        }
        call("initialize", ["clientInfo": ["name": "pacific_codex", "title": "Pacific Codex", "version": "0.1.0"]]) { [weak self] hello, problem in
            guard let self else { return }
            guard hello != nil else { self.fail(problem ?? "Codex did not initialize."); return }
            self.write(["method": "initialized", "params": JSON()])
            self.event?("ready", hello ?? [:], nil)
        }
    }

    func call(_ method: String, _ params: JSON = [:], reply: @escaping Reply) {
        guard !closed else { reply(nil, "Codex is disconnected."); return }
        sequence += 1
        let id = sequence
        replies[id] = reply
        write(["id": id, "method": method, "params": params])
        DispatchQueue.main.asyncAfter(deadline: .now() + 45) { [weak self] in
            guard let self, self.replies[id] != nil else { return }
            self.fail("No response to \(method). Reconnect to refresh the session.")
        }
    }

    func write(_ packet: JSON) {
        guard !closed else { return }
        let stream = input.fileHandleForWriting
        writer.async { [weak self] in
            do {
                var data = try JSONSerialization.data(withJSONObject: packet)
                data.append(10)
                try stream.write(contentsOf: data)
            } catch {
                DispatchQueue.main.async { [weak self] in self?.fail("Unable to reach the Codex process.") }
            }
        }
    }

    private func receive(_ packet: JSON) {
        guard !closed else { return }
        if let method = packet["method"] as? String {
            event?(method, packet["params"] as? JSON ?? [:], packet["id"])
        } else if let id = packet["id"] as? Int, let reply = replies.removeValue(forKey: id) {
            if let error = packet["error"] as? JSON {
                reply(nil, error["message"] as? String ?? "Codex declined the request.")
            } else { reply(packet["result"] as? JSON ?? [:], nil) }
        }
    }

    private func fail(_ message: String) {
        guard !closed else { return }
        close()
        disconnected?(message)
    }
    func close() {
        if closed { return }
        closed = true
        replies.removeAll()
        try? input.fileHandleForWriting.close()
        if child.isRunning { child.terminate() }
    }
    deinit { close() }
}
