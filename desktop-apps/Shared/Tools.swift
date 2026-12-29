import SwiftUI
import AppKit
import Foundation
import PacificApp

protocol ToolModel: WindowCommands {
    var working: Bool { get set }
    var status: String { get set }
    @MainActor static func read(_ url: URL, in window: WindowSession<Self>)
}

protocol ToolApplication: PacificApplication where Model: ToolModel {}

@MainActor extension ToolApplication {
    static var identity: AppIdentity { product }
    static var credits: String { product.developer + "\nArchive support by libarchive" }
    static var quitsOnLastClose: Bool { true }
    static func canClose(_ window: WindowSession<Model>) -> Bool { !window.model.working }
    static func launched(_ window: WindowSession<Model>) {
        if let file = incomingFile() { Model.read(file, in: window) }
    }
}

extension WindowSession where Model: ToolModel {
    func accept(_ urls: [URL]) -> Bool {
        guard !closed, !model.working, urls.count == 1, let url = urls.first, url.isFileURL else { return false }
        Model.read(url, in: self)
        return true
    }

    func run<Value: Sendable>(_ progress: String, _ work: @escaping @Sendable () throws -> Value,
                              _ done: @escaping (inout Model, Value) -> Void) {
        guard !closed, !model.working else { return }
        update { $0.working = true; $0.status = progress }
        load("worker", work: { await Task.detached { Result { try work() } }.value }) { model, result in
            model.working = false
            switch result {
            case .success(let value): done(&model, value)
            case .failure(let error): model.status = error.localizedDescription
            }
        }
    }
}
struct ToolError:LocalizedError {
    let detail:String
    var errorDescription:String? {detail}
}
func runTool(_ arguments:[String],input:Data?=nil) throws -> Data {
    let exe=URL(fileURLWithPath:CommandLine.arguments[0]).resolvingSymlinksInPath().deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Helpers/worker")
    let p=Process(),pipe=Pipe()
    p.executableURL=URL(fileURLWithPath:"/usr/bin/timeout")
    p.arguments=["-k","3","600",exe.path]+arguments
    let source=Pipe()
    if input != nil {p.standardInput=source} else {p.standardInput=FileHandle.nullDevice}
    p.standardOutput=pipe
    p.standardError=FileHandle.nullDevice
    try p.run()
    if let input {
        defer {try? source.fileHandleForWriting.close()}
        try source.fileHandleForWriting.write(contentsOf:input)
    }
    let data=pipe.fileHandleForReading.readDataToEndOfFile()
    p.waitUntilExit()
    if p.terminationReason == .uncaughtSignal || p.terminationStatus >= 128 {
        throw ToolError(detail:"The worker stopped unexpectedly. Check the result before retrying.")
    }
    if p.terminationStatus == 124 {
        throw ToolError(detail:"The operation timed out. Check the result before retrying.")
    }
    guard p.terminationStatus==0 else {
        throw ToolError(detail:data.isEmpty ? "The operation could not finish. Check file access and available space.":String(decoding:data.prefix(350),as:UTF8.self).trimmingCharacters(in:.whitespacesAndNewlines))
    }
    return data
}
@MainActor func selectFile(_ title:String)->URL? {
    let panel=NSOpenPanel()
    panel.title=title
    return panel.runModal() == .OK ? panel.url:nil
}
@MainActor func destination(_ title:String,_ prompt:String,_ folder:URL,_ name:String)->URL? {
    let panel=NSSavePanel()
    panel.directoryURL=folder
    panel.title=title
    panel.prompt=prompt
    panel.nameFieldStringValue=name
    return panel.runModal() == .OK ? panel.url:nil
}
func incomingFile()->URL? {
    CommandLine.arguments.dropFirst().first(where:{$0.hasPrefix("/")}).map{URL(fileURLWithPath:$0)}
}
