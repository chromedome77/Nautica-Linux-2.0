import Foundation
import Glibc

struct Failure: LocalizedError {
    let errorDescription: String?
    init(_ reason: String) { errorDescription = reason }
}

func command(_ path: String, _ arguments: [String], input: Data? = nil, seconds: Int = 60, limit: Int = 64<<20) throws -> Data {
    let p = Process(), out = Pipe(), into = Pipe()
    p.executableURL = URL(fileURLWithPath: "/usr/bin/timeout")
    p.arguments = ["-k", "2", String(seconds), path] + arguments
    p.environment = ProcessInfo.processInfo.environment.merging(["PATH":"/usr/bin", "LC_ALL":"C.UTF-8", "COLUMNS":"10000"]) { _, new in new }
    p.standardInput = into
    p.standardOutput = out
    p.standardError = FileHandle.nullDevice
    try p.run()
    defer { p.waitUntilExit() }
    if let input { try? into.fileHandleForWriting.write(contentsOf: input) }
    try? into.fileHandleForWriting.close()
    var data = Data()
    while let block = try out.fileHandleForReading.read(upToCount: 65536), !block.isEmpty {
        if data.count + block.count > limit {
            try? out.fileHandleForReading.close()
            throw Failure("The result is too large to display.")
        }
        data.append(block)
    }
    p.waitUntilExit()
    guard p.terminationStatus == 0 else {
        let detail = String(decoding: data.prefix(300), as: UTF8.self)
        throw Failure(path.contains("/Helpers/") && !detail.isEmpty ? detail : "Couldn’t complete the request. Check access and try again.")
    }
    return data
}

let contents = URL(fileURLWithPath: CommandLine.arguments[0]).resolvingSymlinksInPath().deletingLastPathComponent().deletingLastPathComponent()
func helper(_ name: String) -> String { contents.appendingPathComponent("Helpers/" + name).path }
let home = URL(fileURLWithPath: ProcessInfo.processInfo.environment["HOME"] ?? NSHomeDirectory())
