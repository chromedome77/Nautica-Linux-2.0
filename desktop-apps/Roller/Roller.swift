import SwiftUI
import AppKit
import Foundation
import PacificApp

@main struct Roller: ToolApplication {
    static let minimumSize = CGSize(width:690,height:450)
    static let windowSize = CGSize(width:850,height:575)
    static func makeModel() -> Archive { Archive() }
    static func content(_ window: WindowSession<Archive>) -> some View { Contents(window:window) }
}

struct Member: Decodable, Identifiable, Sendable {
    let path:String,bytes:Int64,directory:Bool
    var id:String { path }
}

struct Archive: ToolModel {
    enum Action { case open, create, test, extract, reveal, clear }
    var file:URL?, result:URL?
    var members=[Member](), selected=Set<String>()
    var page=ResultPage(size:50), working=false
    var status="Open or drop an archive to inspect it."

    var commands: [AppCommand<Action>] {
        var items: [AppCommand<Action>] = [
            .init(.create,"New…",shortcut:"b",enabled:!working),
            .init(.open,file==nil ? "Open Archive…":"Open…",shortcut:"o",enabled:!working,primary:file==nil)]
        if file != nil {
            items.append(.init(.test,"Test",shortcut:"t",enabled:!working))
            items.append(.init(.extract,selected.isEmpty ? "Extract All…":"Extract Selected…",shortcut:"e",
                               enabled:!working && !members.isEmpty,primary:true))
        }
        if !selected.isEmpty { items.append(.init(.clear,"Clear \(selected.count) selected",enabled:!working)) }
        if result != nil { items.append(.init(.reveal,"Show in Finder",enabled:!working)) }
        return items
    }

    @MainActor static func read(_ url: URL, in window: WindowSession<Self>) {
        list(url, in:window, creating:[])
    }

    @MainActor static func list(_ url: URL, in window: WindowSession<Self>, creating paths: [String]) {
        window.update { $0.result=nil }
        window.run(paths.isEmpty ? "Reading…":"Compressing…", {
            if !paths.isEmpty { _ = try runTool(["create",url.path]+paths) }
            return try JSONDecoder().decode([Member].self,from:runTool(["list",url.path]))
        }) { model, entries in
            model.file=url; model.members=entries; model.page=ResultPage(size:50); model.selected=[]
            model.status="\(entries.count) items   ·   "+ByteCountFormatter.string(fromByteCount:entries.reduce(0){$0+$1.bytes},countStyle:.file)+" unpacked"
        }
    }

    @MainActor static func dispatch(_ action:Action, in window:WindowSession<Self>) {
        let model=window.model
        switch action {
        case .open:
            if let url=selectFile("Choose an archive") { read(url,in:window) }
        case .create:
            let panel=NSOpenPanel()
            panel.canChooseDirectories=true;panel.allowsMultipleSelection=true
            panel.title="Select files and folders"
            guard panel.runModal() == .OK,let first=panel.urls.first,
                  let save=destination("Choose .zip, .7z, .tar, .tar.gz, .tar.xz or .tar.zst","Compress",first.deletingLastPathComponent(),"Archive.zip") else {return}
            list(save,in:window,creating:panel.urls.map(\.path))
        case .test:
            guard let url=model.file else { return }
            window.run("Testing every entry…",{ try runTool(["test",url.path]) }) { model,_ in
                model.status="All entries could be read."
            }
        case .extract:
            guard let url=model.file, let folder=destination("Extract into a new folder","Extract",url.deletingLastPathComponent(),url.deletingPathExtension().lastPathComponent+" files") else { return }
            let args=["extract",url.path,folder.path]+model.selected.sorted()
            window.update { $0.result=nil }
            window.run("Extracting…",{ try runTool(args) }) { model,_ in
                model.result=folder;model.status="Saved in "+folder.lastPathComponent
            }
        case .reveal:
            if let url=model.result { NSWorkspace.shared.activateFileViewerSelecting([url]) }
        case .clear: window.update { $0.selected=[] }
        }
    }
}

struct Contents: View {
    let window: WindowSession<Archive>
    var body: some View {
        let model=window.model
        let file=model.file, selected=model.selected, working=model.working
        VStack(alignment:.leading,spacing:15){
            HStack(spacing:10){
                Image(systemName:"archivebox.fill").foregroundStyle(.blue).font(.title)
                Text(file?.lastPathComponent ?? "Roller").font(.title2).lineLimit(1).truncationMode(.middle)
                Spacer()
                if working {ProgressView().controlSize(.small)}
                window.button(.create)
                window.button(.open)
                window.button(.test).accessibilityHint("Read every entry without extracting files")
                window.button(.extract)
            }
            Divider()
            if file==nil {
                Spacer()
                VStack(spacing:13){
                    Image(systemName:"archivebox").font(.system(size:52)).foregroundStyle(.blue)
                    Text("Drop an archive here").font(.title)
                    Text("Browse files, test the archive or extract just what you need.").foregroundStyle(.secondary)
                    Text("ZIP    ·    7z    ·    tar    ·    gzip    ·    xz    ·    zstd").font(.caption)
                }.frame(maxWidth:.infinity)
                Spacer()
            } else {
                window.button(.clear)
                window.results("Find a file or folder",items:model.members,page:\.page,
                               matching:{$0.path.localizedCaseInsensitiveContains($1)}) { visible in
                    ScrollView {
                        VStack(spacing:6) {
                            if visible.isEmpty { Text("No matching entries").foregroundStyle(.secondary) }
                            ForEach(Array(visible)) { item in
                                HStack(spacing:12) {
                                    Image(systemName:item.directory ? "folder.fill":"doc").foregroundStyle(.secondary)
                                    window.choice(item.path,id:item.path,selection:\.selected,enabled:!working)
                                    Spacer()
                                    Text(item.directory ? "Folder":ByteCountFormatter.string(fromByteCount:item.bytes,countStyle:.file)).foregroundStyle(.secondary)
                                }.padding(7).background(Color.blue.opacity(selected.contains(item.path) ? 0.12:0)).cornerRadius(6)
                                Divider()
                            }
                        }.frame(maxWidth:.infinity)
                    }.frame(maxHeight:.infinity)
                }
            }
            Divider()
            HStack{
                PacificStatus(model.status)
                Spacer()
                window.button(.reveal)
            }
        }.padding(22).disabled(working)
        .dropDestination(for:URL.self){urls,_ in window.accept(urls)}
    }
}
