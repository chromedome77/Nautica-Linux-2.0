import SwiftUI

/// Files and folders inside the app's walls, where Finder's own dialog can't be asked. It offers what Tern may see and nothing else:
/// its folder in Downloads, and folders shared with it in App Permissions. Outside the walls Finder's dialog is used.
struct Picker {
    enum Kind { case file, files, folder, save }
    struct Entry: Identifiable { let url: URL, folder: Bool, detail: String; var id: String { url.path } }
    let title: String, kind: Kind, ends: [String], then: ([URL]) -> Void
    var root: URL, at: URL, chosen: [URL] = [], name = "", leaving = false

    static let own = URL(fileURLWithPath: "/home/app/Downloads")
    static var roots: [(name: String, url: URL)] {
        let fm = FileManager.default
        try? fm.createDirectory(at: own, withIntermediateDirectories: true)
        let shared = ((try? fm.contentsOfDirectory(atPath: "/shared")) ?? []).sorted().map { (name: $0, url: URL(fileURLWithPath: "/shared/" + $0)) }
        return [(name: Browser.lent?.replacingOccurrences(of: "/", with: " › ") ?? "Tern’s own home", url: own)] + shared
    }
    var entries: [Entry] {
        let keys: Set<URLResourceKey> = [.isDirectoryKey, .fileSizeKey, .contentModificationDateKey]
        let all = (try? FileManager.default.contentsOfDirectory(at: at, includingPropertiesForKeys: Array(keys), options: .skipsHiddenFiles)) ?? []
        return all.compactMap { u -> (Entry, Date)? in
            let v = try? u.resourceValues(forKeys: keys), folder = v?.isDirectory ?? false
            if !folder, kind == .folder || kind == .save || !(ends.isEmpty || ends.contains(u.pathExtension.lowercased())) { return nil }
            return (Entry(url: u, folder: folder, detail: folder ? "" : ByteCountFormatter.string(fromByteCount: Int64(v?.fileSize ?? 0), countStyle: .file)), v?.contentModificationDate ?? .distantPast)
        }.sorted { $0.0.folder != $1.0.folder ? $0.0.folder : $0.1 > $1.1 }.prefix(400).map(\.0)
    }
    /// One name, never a path.
    static func clean(_ s: String) -> String? {
        let t = s.trimmingCharacters(in: .whitespacesAndNewlines)
        return t.isEmpty || t.hasPrefix(".") || t.contains("/") || t.utf8.count > 200 || t.unicodeScalars.contains { $0.value < 32 } ? nil : t
    }
}

extension Browser {
    /// Every place in Tern that needs a file comes here. An empty list means Cancel.
    func pick(_ title: String, _ kind: Picker.Kind, ends: [String] = [], name: String = "", from: String? = nil, then: @escaping ([URL]) -> Void) {
        guard Self.boxed else {
            if kind == .save {
                let p = NSSavePanel(); p.title = title; p.nameFieldStringValue = name; p.allowsOtherFileTypes = true
                return then(p.runModal() == .OK ? [p.url].compactMap { $0 } : [])
            }
            let p = NSOpenPanel(); p.title = title; p.canChooseDirectories = kind == .folder; p.canChooseFiles = kind != .folder; p.canCreateDirectories = kind == .folder
            p.allowsMultipleSelection = kind == .files
            if !ends.isEmpty { p.allowedFileTypes = ends }
            if let from { p.directoryURL = URL(fileURLWithPath: from) }
            return then(p.runModal() == .OK ? p.urls : [])
        }
        guard picker == nil else { return then([]) }
        page?.unfocus()
        let roots = Picker.roots, root = roots.first { r in from.map { $0 == r.url.path || $0.hasPrefix(r.url.path + "/") } ?? false }?.url ?? roots[0].url
        var at = root
        if let from, from.hasPrefix(root.path + "/"), FileManager.default.fileExists(atPath: from) { at = URL(fileURLWithPath: from) }
        picker = Picker(title: title, kind: kind, ends: ends, then: then, root: root, at: at, name: name); redraw()
    }
    func picked(_ yes: Bool) {
        guard let p = picker else { return }
        var out: [URL] = []
        if yes {
            switch p.kind {
            case .folder: out = [p.at]
            case .save:
                guard let n = Picker.clean(p.name) else { return }
                out = [p.at.appendingPathComponent(n)] // the engine finds a free name next to what is there
            default: guard !p.chosen.isEmpty else { return }; out = p.chosen
            }
        }
        picker = nil; redraw(); p.then(out)
        if collection == nil, !start { page?.focus() }
    }
    func open(_ e: Picker.Entry) {
        guard var p = picker else { return }
        if e.folder { p.at = e.url; p.chosen = [] }
        else if p.kind == .files { if let i = p.chosen.firstIndex(of: e.url) { p.chosen.remove(at: i) } else { p.chosen.append(e.url) } }
        else { p.chosen = [e.url] }
        picker = p; redraw()
    }
    func newFolder() {
        guard let p = picker, let n = Picker.clean(p.name) else { return }
        let u = p.at.appendingPathComponent(n)
        do { try FileManager.default.createDirectory(at: u, withIntermediateDirectories: false); picker?.at = u; picker?.name = ""; redraw() }
        catch { tell("The folder couldn’t be made", FileManager.default.fileExists(atPath: u.path) ? "There is already something named “\(n)”." : "Tern may only read here.") }
    }
}

struct PickerView: View {
    let browser: Browser, picker: Picker, p: Palette
    var body: some View {
        let list = picker.entries, files = picker.kind == .file || picker.kind == .files, ready = files ? !picker.chosen.isEmpty : true
        VStack(alignment: .leading, spacing: 14) {
            Text(picker.title).font(.system(size: 16, weight: .semibold)).foregroundColor(p.text)
            HStack(spacing: 8) {
                ForEach(Picker.roots, id: \.name) { r in
                    Text(r.name).font(.system(size: 12, weight: r.url == picker.root ? .semibold : .regular)).foregroundColor(r.url == picker.root ? p.accent : p.text)
                        .padding(.horizontal, 12).frame(height: 28).background(p.field).cornerRadius(8)
                        .onTapGesture { browser.picker?.root = r.url; browser.picker?.at = r.url; browser.picker?.chosen = []; browser.redraw() }
                }
                if picker.at != picker.root {
                    Text("‹ " + picker.at.lastPathComponent).font(.system(size: 12)).foregroundColor(p.text).lineLimit(1).padding(.horizontal, 12).frame(height: 28).background(p.field).cornerRadius(8)
                        .onTapGesture { browser.picker?.at = picker.at.deletingLastPathComponent(); browser.picker?.chosen = []; browser.redraw() }
                }
                Spacer()
            }
            ScrollView {
                VStack(alignment: .leading, spacing: 2) {
                    if list.isEmpty { Text(files ? "No files here. Put the file in this folder with Finder, then open this again." : "No folders here yet.").font(.system(size: 13)).foregroundColor(p.faint).padding(12) }
                    ForEach(list) { e in
                        let on = picker.chosen.contains(e.url)
                        HStack(spacing: 10) {
                            Image(systemName: e.folder ? "folder" : "doc").font(.system(size: 14)).foregroundColor(on ? p.onAccent : p.accent).frame(width: 18)
                            Text(e.url.lastPathComponent).font(.system(size: 13)).foregroundColor(on ? p.onAccent : p.text).lineLimit(1)
                            Spacer()
                            Text(e.folder ? "›" : e.detail).font(.system(size: 12)).foregroundColor(on ? p.onAccent : p.faint)
                        }.padding(.horizontal, 12).frame(height: 32).background(on ? p.accent : p.toolbar).cornerRadius(8).onTapGesture { browser.open(e) }
                    }
                }
            }.frame(height: 232)
            if !files {
                HStack(spacing: 8) {
                    TextField(picker.kind == .save ? "File name" : "Name of a new folder", text: Binding(get: { browser.picker?.name ?? "" }, set: { browser.picker?.name = $0; browser.picker?.leaving = false })).textFieldStyle(.roundedBorder).font(.system(size: 13))
                    if picker.kind == .folder { Text("New Folder").font(.system(size: 12, weight: .medium)).foregroundColor(p.text).padding(.horizontal, 12).frame(height: 28).background(p.field).cornerRadius(8).onTapGesture { browser.newFolder() } }
                }
            }
            HStack(spacing: 10) {
                if Browser.lent == nil { Text("Choose “Own folder in Downloads” for Tern in App Permissions to share files with Finder.").font(.system(size: 11)).foregroundColor(p.faint) }
                Spacer()
                Text("Cancel").font(.system(size: 13, weight: .medium)).foregroundColor(p.text).padding(.horizontal, 16).frame(height: 32).background(p.field).cornerRadius(8).onTapGesture { browser.picked(false) }
                Text(picker.kind == .save ? "Save" : picker.kind == .folder ? "Use This Folder" : picker.chosen.count > 1 ? "Choose \(picker.chosen.count) Files" : "Choose").font(.system(size: 13, weight: .semibold)).foregroundColor(p.onAccent)
                    .padding(.horizontal, 20).frame(height: 32).background(p.accent).cornerRadius(8).opacity(ready ? 1 : 0.45).onTapGesture { browser.picked(true) }
            }
        }.padding(24).frame(width: 560).background(p.toolbar).cornerRadius(14).overlay(RoundedRectangle(cornerRadius: 14).stroke(p.field, lineWidth: 1)).frame(maxWidth: .infinity, maxHeight: .infinity).background(p.page)
    }
}
