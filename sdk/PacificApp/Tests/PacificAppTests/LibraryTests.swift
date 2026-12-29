import Testing
import Foundation
import PacificAppCore

@Test func privateLibrary() throws {
    let fm=FileManager.default
    let home=fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try fm.createDirectory(at:home,withIntermediateDirectories:false)
    defer {try? fm.removeItem(at:home)}
    let id="local.nautica.Probe"
    let a=try ApplicationLibrary(id,home:home)
    for url in [a.caches,a.logs,a.support,a.savedState] {
        #expect(try fm.attributesOfItem(atPath:url.path)[.posixPermissions] as? Int == 0o700)
    }
    let state=try PropertyListEncoder().encode(["color":"sage"])
    try state.write(to:a.preferences)
    let b=try ApplicationLibrary(id,home:home)
    #expect(try Data(contentsOf:b.preferences)==state)
    #expect(throws:Error.self){try ApplicationLibrary("../escape",home:home)}
    try fm.removeItem(at:a.caches)
    try fm.createSymbolicLink(at:a.caches,withDestinationURL:home)
    #expect(throws:Error.self){try ApplicationLibrary(id,home:home)}
}
