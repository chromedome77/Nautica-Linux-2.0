import Foundation

extension Extension {
    static let resources = URL(fileURLWithPath: Bundle.main.bundlePath + "/Contents/Resources/Extensions")
    static let faq = "Developer FAQ.md"

    // Import and export copy only the validated snapshot, never other files or links in the source directory.
    func write(to directory: URL) throws {
        let fm = FileManager.default
        try fm.createDirectory(at: directory, withIntermediateDirectories: false)
        do {
            var info: [String: Any] = ["Identifier": id, "Name": name, "Version": version, "Developer": developer,
                                       "Summary": summary, "Sites": sites, "Block": blocks, "RunAt": early ? "start" : "end"]
            for (key, file, text) in [("Script", "Script.js", script), ("Style", "Style.css", style)] where !text.isEmpty {
                info[key] = file
                try text.write(to: directory.appendingPathComponent(file), atomically: true, encoding: .utf8)
            }
            try PropertyListSerialization.data(fromPropertyList: info, format: .xml, options: 0)
                .write(to: directory.appendingPathComponent("Extension.plist"), options: .atomic)
        } catch { try? fm.removeItem(at: directory); throw error }
    }

    static func export(_ list: [Extension], to parent: URL) throws -> URL {
        let fm = FileManager.default
        var folder = parent.appendingPathComponent("Tern Extensions"), n = 1
        while fm.fileExists(atPath: folder.path) { n += 1; folder = parent.appendingPathComponent("Tern Extensions \(n)") }
        try fm.createDirectory(at: folder, withIntermediateDirectories: false)
        do {
            try fm.copyItem(at: resources.appendingPathComponent(faq), to: folder.appendingPathComponent(faq))
            for x in list {
                let name = x.id.hasPrefix(".") ? "Extension " + x.id : x.id
                try x.write(to: folder.appendingPathComponent(name + ".ternextension"))
            }
            return folder
        } catch { try? fm.removeItem(at: folder); throw error }
    }
}

extension Browser {
    func saveExtensions() {
        pick("Save extensions and Developer FAQ in a new folder", .folder, from: settings.folder) { [self] in
            guard let parent = $0.first else { return }
            do {
                let saved = try Extension.export(extensions, to: parent)
                let path = saved.path.replacingOccurrences(of: "/home/app/Downloads", with: Self.lent ?? "Tern’s private Downloads")
                if Self.boxed && Self.lent == nil {
                    tell("Saved in \(path)", "This copy is inside Tern. To save a copy in Finder, choose App Permissions → Tern → Files → Own folder in Downloads, reopen Tern and save again.")
                } else { say("Saved \(extensions.count) extensions and the Developer FAQ in \(path).") }
            } catch { tell("Couldn’t save extensions", "Choose a writable folder with enough space. " + error.localizedDescription) }
        }
    }
}
