// Run with swift CodexProbe.swift from a regular host terminal.
// Tests Pacific's private Codex without your account, projects, or an agent turn.
// This synchronous probe belongs outside the renderer and the UI event loop.
import Foundation
import Glibc

typealias Object = [String: Any]
enum ProbeError: Error { case unexpectedReply, unexpectedRequest, closed, oversized, server(String) }

func probe() throws {
    let fm = FileManager.default
    let home = fm.homeDirectoryForCurrentUser
    let runtime = home.appendingPathComponent(".local/lib/pacific-native/runtime").resolvingSymlinksInPath()
    let scratch = home.appendingPathComponent(".cache/pacific-probe-\(UUID().uuidString)")
    try fm.createDirectory(at: scratch, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
    defer { try? fm.removeItem(at: scratch) }
    let process = Process(), input = Pipe(), output = Pipe()
    process.executableURL = runtime.appendingPathComponent("bin/codex")
    process.arguments = ["app-server", "--stdio"]
    process.environment = [
        "HOME": scratch.path, "CODEX_HOME": scratch.path,
        "PATH": runtime.path + "/bin:/usr/bin", "LANG": "C.UTF-8",
        "LD_LIBRARY_PATH": runtime.path + "/lib"
    ]
    process.currentDirectoryURL = scratch
    process.standardInput = input
    process.standardOutput = output
    let start = DispatchTime.now().uptimeNanoseconds
    try process.run()
    defer {
        try? input.fileHandleForWriting.close()
        if process.isRunning { process.terminate() }
        process.waitUntilExit()
    }
    func send(_ json: Object) throws {
        var bytes = try JSONSerialization.data(withJSONObject: json)
        bytes.append(10)
        try input.fileHandleForWriting.write(contentsOf: bytes)
    }
    var buffer = Data()
    func reply(_ id: Int) throws -> Object {
        while true {
            if let end = buffer.firstIndex(of: 10) {
                let bytes = buffer[..<end]
                buffer.removeSubrange(...end)
                guard let object = try JSONSerialization.jsonObject(with: bytes) as? Object else {
                    throw ProbeError.unexpectedReply
                }
                if object["method"] != nil {
                    if object["id"] != nil { throw ProbeError.unexpectedRequest }
                    continue // Notifications can arrive between requests.
                }
                guard object["id"] as? Int == id else { throw ProbeError.unexpectedReply }
                if let error = object["error"] as? Object { throw ProbeError.server(error["message"] as? String ?? "RPC error") }
                guard let result = object["result"] as? Object else { throw ProbeError.unexpectedReply }
                return result
            }
            guard buffer.count < 4_194_304 else { throw ProbeError.oversized }
            var fd = pollfd(fd: output.fileHandleForReading.fileDescriptor, events: Int16(POLLIN), revents: 0)
            guard poll(&fd, 1, 5000) > 0 else { throw ProbeError.closed }
            let bytes = output.fileHandleForReading.availableData
            guard !bytes.isEmpty else { throw ProbeError.closed }
            buffer.append(bytes)
        }
    }
    let client = ["name": "pacific_native_probe", "title": "Pacific Native Probe", "version": "0.1.0"]
    try send(["id": 1, "method": "initialize", "params": ["clientInfo": client]])
    let hello = try reply(1)
    guard let agent = hello["userAgent"] as? String else { throw ProbeError.unexpectedReply }
    try send(["method": "initialized", "params": Object()])
    let ready = DispatchTime.now().uptimeNanoseconds
    print("Connected to \(agent) in \((ready-start)/1_000_000) ms")
    try send(["id": 2, "method": "thread/list", "params": ["limit": 1]])
    let threads = try reply(2)
    guard let data = threads["data"] as? [Object], data.isEmpty else { throw ProbeError.unexpectedReply }
    print("thread/list returned an empty test profile in \((DispatchTime.now().uptimeNanoseconds-ready)/1_000_000) ms")
}

signal(SIGPIPE, SIG_IGN)
do { try probe() } catch { print("Probe failed. \(error)"); exit(1) }
