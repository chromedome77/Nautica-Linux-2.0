import SwiftUI
import AppKit

@main struct ArchiveApp: App {
    var body: some Scene {
        Window("Archive",id:"archive") { Library().frame(minWidth:630,minHeight:410) }.defaultSize(width:810,height:555)
            .commands { CommandGroup(replacing:.appInfo) { Button("About Archive") { about() } } }
    }
}
struct Library: View {
    @State private var archive: URL?
    @State private var items = [Entry]()
    @State private var busy = false
    @State private var search = ""
    @State private var message = "Open an archive or create a ZIP or tar.gz file."
    @State private var result: URL?
    @State private var page = 0
    func load(_ file: URL, sources: [URL] = []) {
        busy = true; message = sources.isEmpty ? "Reading…" : "Compressing…"; result = nil
        Task {
            do {
                let list = try await Task.detached {
                    if !sources.isEmpty { _ = try command(helper("archive-tool"),["create",file.path]+sources.map(\.path),seconds:540) }
                    return try JSONDecoder().decode([Entry].self,from:command(helper("archive-tool"),["list",file.path]))
                }.value
                items = list; archive = file; search = ""; page = 0
                message = "\(list.count) items   ·   "+ByteCountFormatter.string(fromByteCount:list.reduce(0){$0+$1.bytes},countStyle:.file)+" unpacked"
                if !sources.isEmpty { message = "Saved   ·   "+message; result = file }
            } catch { message = error.localizedDescription; archive = nil; items = [] }
            busy = false
        }
    }
    func openFile() {
        let open = NSOpenPanel()
        open.title = "Open an archive"
        if open.runModal() == .OK, let file = open.url { load(file) }
    }
    func create() {
        let open = NSOpenPanel()
        open.title = "Choose files or folders to compress"
        open.allowsMultipleSelection = true; open.canChooseDirectories = true
        guard open.runModal() == .OK, let first = open.url else { return }
        let save = NSSavePanel()
        save.title = "Save a new .zip or .tar.gz file"
        save.nameFieldStringValue = (open.urls.count == 1 ? first.lastPathComponent : "Archive") + ".zip"
        save.directoryURL = first.deletingLastPathComponent()
        if save.runModal() == .OK, let file = save.url { load(file,sources:open.urls) }
    }
    func extract(_ file: URL) {
        let save = NSSavePanel()
        save.title = "Name a new folder for the extracted files"
        save.prompt = "Extract"
        save.nameFieldStringValue = file.deletingPathExtension().lastPathComponent+" files"
        save.directoryURL = file.deletingLastPathComponent()
        guard save.runModal() == .OK,let folder = save.url else { return }
        message = "Extracting…"; busy = true; result = nil
        Task {
            do {
                _ = try await Task.detached { try command(helper("archive-tool"),["extract",file.path,folder.path],seconds:540) }.value
                message = "Extracted to "+folder.lastPathComponent; result = folder
            } catch { message = error.localizedDescription }
            busy = false
        }
    }
    var body: some View {
        VStack(alignment:.leading,spacing:15) {
            HStack {
                Text(archive?.lastPathComponent ?? "Archive").font(.system(size:23,weight:.bold)).lineLimit(1)
                Spacer()
                if busy { ProgressView().controlSize(.small) }
                Button("Create…") { create() }.disabled(busy)
                if let archive {
                    Button("Open…") { openFile() }.disabled(busy)
                    Primary("Extract…") { extract(archive) }.disabled(busy || items.isEmpty)
                } else { Primary("Open archive…") { openFile() }.disabled(busy) }
            }
            Divider()
            if archive == nil {
                Spacer()
                VStack(spacing:12) {
                    Image(systemName:"archivebox").font(.system(size:54)).foregroundStyle(.blue)
                    Text("Drop an archive here").font(.title2)
                    Text("Preview ZIP, tar, 7z and other supported archives.").foregroundStyle(.secondary)
                    Text("Extract into a new folder without replacing existing files.").foregroundStyle(.secondary)
                }.frame(maxWidth:.infinity)
                Spacer()
            } else {
                TextField("Filter by path",text:$search).textFieldStyle(.roundedBorder).onChange(of:search) { _ in page = 0 }
                let shown = items.filter { search.isEmpty || $0.path.localizedCaseInsensitiveContains(search) }
                ScrollView {
                    VStack(spacing:8) {
                        ForEach(Array(shown.dropFirst(page*70).prefix(70))) { item in
                            HStack {
                                Image(systemName:item.directory ? "folder.fill" : "doc").foregroundStyle(.blue)
                                Text(item.path).lineLimit(1).truncationMode(.middle)
                                Spacer()
                                Text(item.size).foregroundStyle(.secondary)
                            }
                            Divider()
                        }
                    }.frame(maxWidth:.infinity)
                }.frame(maxHeight:.infinity)
                if shown.count>70 {
                    HStack {
                        Button("Previous") { page -= 1 }.disabled(page == 0)
                        Text("Page \(page+1) of \((shown.count+69)/70)")
                        Button("Next") { page += 1 }.disabled((page+1)*70 >= shown.count)
                    }
                }
            }
            Divider()
            HStack {
                Text(message).foregroundStyle(.secondary).fixedSize(horizontal:false,vertical:true)
                Spacer()
                if let result { Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([result]) } }
            }
        }.padding(22)
        .dropDestination(for:URL.self) { urls,_ in
            guard !busy,let url = urls.first,url.isFileURL else { return false }
            load(url); return true
        }
        .onAppear {
            if let path = CommandLine.arguments.dropFirst().first, path.hasPrefix("/") { load(URL(fileURLWithPath:path)) }
        }
    }
}
