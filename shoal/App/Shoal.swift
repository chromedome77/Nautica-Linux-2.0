import SwiftUI
import AppKit
import PacificApp
import Foundation

enum Category:String, CaseIterable, Codable, Identifiable {
    case app, alias, folder, key
    var id:String { rawValue }
    var title:String { switch self {case .app:"Apps";case .alias:"Aliases";case .folder:"Folders";case .key:"API Keys"} }
    var icon:String { switch self {case .app:"app";case .alias:"terminal";case .folder:"folder";case .key:"key"} }
    var example:String { switch self {case .app:"editor";case .alias:"recent";case .folder:"work";case .key:"SERVICE_KEY"} }
    var label:String { switch self {case .app:"Application or executable";case .alias:"Command and arguments";case .folder:"Folder";case .key:"Key value"} }
    var subtitle:String { switch self {
        case .app:"Open a trusted app or run an executable by its short name."
        case .alias:"Give a command a short name. Quote arguments that contain spaces."
        case .folder:"Bookmark a folder. Use @ before its name to jump there."
        case .key:"Save a key in the system keyring. Only the selected program and its children receive it."
    } }
    var hint:String { switch self {
        case .app:"Choose an .app bundle or executable"; case .alias:"ls -lt"; case .folder:"~/Projects"; case .key:"Paste a key to save it"
    } }
    func usage(_ name:String) -> String {
        let n=name.isEmpty ? example:name
        switch self {case .folder:return "go @"+n;case .key:return "with-key "+n+" program";default:return n}
    }
}
struct Row:Decodable, Sendable { let kind:Category, value:String }
typealias Rows=[String:Row]
struct Failure:LocalizedError {
    let message:String
    var errorDescription:String? {message}
}
func request(_ args:[String], secret:String?=nil) throws -> Rows {
    let root=URL(fileURLWithPath:CommandLine.arguments[0]).resolvingSymlinksInPath().deletingLastPathComponent().deletingLastPathComponent()
    let p=Process(), output=Pipe(), input=Pipe()
    p.executableURL=URL(fileURLWithPath:"/usr/bin/timeout")
    p.arguments=["-k","2","45",root.appendingPathComponent("Helpers/shoal-store").path]+args
    p.standardOutput=output
    p.standardError=output
    p.standardInput=secret == nil ? FileHandle.nullDevice:input.fileHandleForReading
    try p.run()
    if let value=secret {
        try input.fileHandleForWriting.write(contentsOf:Data(value.utf8))
        try input.fileHandleForWriting.close()
    }
    let data=output.fileHandleForReading.readDataToEndOfFile()
    p.waitUntilExit()
    guard p.terminationStatus==0 else {
        let message=String(decoding:data.prefix(400),as:UTF8.self).trimmingCharacters(in:.whitespacesAndNewlines)
        throw Failure(message:message.hasPrefix("Shoal:") ? message:"Could not complete this request. Check permissions and refresh.")
    }
    if args[0]=="store" || args[0]=="forget" {return try request(["keys"])}
    return try JSONDecoder().decode(Rows.self,from:data)
}

struct Board: WindowCommands {
    enum Action {case save, refresh, choose, clear}
    var category=Category.app, rows=Rows(), keys=Rows()
    var name="",value="",search="",notice="",editing="",secret=""
    var busy=false,confirm=false,failed=false
    var current:Rows {category == .key ? keys:rows}
    var names:[String] {current.filter{$0.value.kind==category && (search.isEmpty || $0.key.localizedCaseInsensitiveContains(search) || $0.value.value.localizedCaseInsensitiveContains(search))}.keys.sorted()}
    var commands:[AppCommand<Action>] {
        var items:[AppCommand<Action>]=[
            .init(.refresh,"Refresh",shortcut:"r",enabled:!busy),
            .init(.save,editing.isEmpty ? "Add":"Save Changes",shortcut:"s",enabled:!busy && !confirm && !name.isEmpty && !(category == .key ? secret:value).isEmpty,primary:true),
            .init(.clear,"Clear",shortcut:"l",enabled:!busy)]
        if category == .app || category == .folder {items.append(.init(.choose,"Choose…",shortcut:"o",enabled:!busy))}
        return items
    }
    mutating func reset(){
        name="";value="";secret="";editing="";confirm=false;failed=false;notice=""
    }
    @MainActor static func load(_ w:WindowSession<Self>,_ args:[String],_ note:String="",secret:String?=nil){
        guard !w.model.busy else{return}
        let isKey=w.model.category == .key
        w.update{$0.busy=true;$0.secret="";$0.notice="";$0.failed=false;$0.confirm=false}
        w.load("store",work:{await Task.detached {Result {try request(args,secret:secret)}}.value}){model,result in
            model.busy=false
            switch result {
            case .success(let list):
                if isKey {model.keys=list} else {model.rows=list}
                model.reset();model.notice=note
            case .failure(let error):model.failed=true;model.notice=error.localizedDescription
            }
        }
    }
    @MainActor static func dispatch(_ action:Action,in w:WindowSession<Self>){
        let b=w.model
        switch action {
        case .clear:w.update{$0.reset()}
        case .refresh:load(w,[b.category == .key ? "keys":"list"])
        case .choose:
            let panel=NSOpenPanel()
            panel.title=b.category.label
            panel.canChooseDirectories=true
            panel.canChooseFiles=b.category == .app
            panel.directoryURL=b.category == .app ? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Applications"):FileManager.default.homeDirectoryForCurrentUser
            guard panel.runModal() == .OK,let url=panel.url else{return}
            w.update{
                $0.value=url.path
                if $0.name.isEmpty {$0.name=url.deletingPathExtension().lastPathComponent.lowercased().filter{$0.isLetter || $0.isNumber || $0=="-"}}
            }
        case .save:
            if b.category == .key {
                if b.editing.isEmpty && b.keys[b.name] != nil {w.update{$0.notice="Select this key to replace it.";$0.failed=true;$0.secret=""};return}
                load(w,["store",b.name],"Saved to the system keyring.",secret:b.secret)
            } else {
                load(w,["save",b.category.rawValue,b.name,b.rows[b.editing]?.value ?? "",b.value],"Saved. Run shortcuts in an open Shoal session to refresh it.")
            }
        }
    }
}

@main struct Shoal: PacificApplication {
    static let identity=AppIdentity("Shoal",identifier:"org.nautica.Shoal",developer:"User 0101 + Codex",version:"1.0.0",build:1)
    static let windowSize=CGSize(width:860,height:570)
    static let minimumSize=CGSize(width:790,height:530)
    static let credits=identity.developer+"\nShell based on fish 4.10.0 by the fish contributors"
    static let allowsNewWindows=false, quitsOnLastClose=true
    static func makeModel()->Board {Board()}
    static func launched(_ window:WindowSession<Board>){ window.send(.refresh) }
    static func canClose(_ window:WindowSession<Board>)->Bool {!window.model.busy}
    static func content(_ window:WindowSession<Board>)->some View {Panel(w:window)}
}
struct Panel: View {
    let w:WindowSession<Board>
    var b:Board {w.model}
    var c:Category {b.category}
    func select(_ category:Category){
        guard !b.busy else{return}
        w.update{$0.reset();$0.category=category;$0.search=""}
        w.send(.refresh)
    }
    var body:some View {
        HStack(spacing:0){
            VStack(alignment:.leading,spacing:12){
                HStack(spacing:9){
                    Image(systemName:"terminal").font(.title).foregroundStyle(.blue)
                    Text("Shoal").font(.title).bold()
                }.padding(.bottom,16)
                ForEach(Category.allCases){kind in
                    Button(action:{select(kind)}){
                        HStack(spacing:10){
                            Image(systemName:kind.icon).foregroundStyle(.blue).frame(width:20)
                            Text(kind.title)
                            Spacer()
                        }.padding(10).frame(maxWidth:.infinity)
                    }.buttonStyle(.plain).background(Color.blue.opacity(kind==c ? 0.17:0)).cornerRadius(8)
                }
                Spacer()
                Divider()
                Text("Start in Terminal").font(.headline)
                Text("shoal").font(.system(size:16,design:.monospaced)).foregroundStyle(.blue)
                Text("Type shoal-help for examples or exit to return.").font(.callout).foregroundStyle(.secondary)
            }.padding(19).frame(width:204).frame(maxHeight:.infinity).background(Color.secondary.opacity(0.07))
            Divider()
            VStack(alignment:.leading,spacing:13){
                HStack {
                    Text(c.title).font(.title).bold()
                    Spacer()
                    if b.busy {ProgressView().controlSize(.small)}
                    w.button(.refresh)
                }
                Text(c.subtitle).foregroundStyle(.secondary).fixedSize(horizontal:false,vertical:true)
                editor
                HStack {
                    Text("Saved").font(.headline)
                    Spacer()
                    TextField("Filter by name",text:w.binding(\.search)).frame(width:186)
                }
                Divider()
                ScrollView {
                    VStack(alignment:.leading,spacing:7) {
                        if b.names.isEmpty {
                            Text(b.busy ? "Loading…" : b.search.isEmpty ? "Your saved "+c.title.lowercased()+" will appear here.":"No matches").foregroundStyle(.secondary).padding(.vertical,9)
                        }
                        ForEach(b.names,id:\.self){name in
                            HStack(spacing:10){
                                Text(name).bold().lineLimit(1)
                                Text(b.current[name]?.value ?? "").lineLimit(1).truncationMode(.middle).foregroundStyle(.secondary)
                                Spacer()
                                Button(c == .key ? "Replace":"Edit"){
                                    w.update{$0.reset();$0.editing=name;$0.name=name;$0.value=$0.current[name]?.value ?? ""}
                                }
                                Button("Remove",role:.destructive){
                                    w.update{$0.reset();$0.editing=name;$0.name=name;$0.confirm=true}
                                }
                            }
                            Divider()
                        }
                    }.frame(maxWidth:.infinity,alignment:.leading)
                }.frame(maxHeight:.infinity)
                Divider()
                Text(b.notice.isEmpty ? (c == .key ? "Choose a program you trust. Saved values stay hidden.":"Short names work inside Shoal. Existing commands keep their names.") : b.notice)
                    .font(.callout).foregroundStyle(b.failed ? Color.red:Color.secondary).lineLimit(2)
            }.padding(24).frame(maxWidth:.infinity,maxHeight:.infinity)
        }.disabled(b.busy)
    }
    @ViewBuilder var editor:some View {
        VStack(alignment:.leading,spacing:11){
            if b.confirm {
                Text("Remove "+b.name+"?").font(.headline)
                Text(c == .key ? "This deletes the value from your system keyring.":"This removes the shortcut and leaves the original in place.")
                HStack{
                    Spacer()
                    Button("Cancel"){w.update{$0.reset()}}
                    Button("Confirm Removal",role:.destructive){
                        let args=c == .key ? ["forget",b.name]:["remove",c.rawValue,b.name,b.rows[b.name]?.value ?? ""]
                        Board.load(w,args,"Removed "+b.name+".")
                    }
                }
            }else{
                HStack{
                    Text(c == .key ? "Variable":"Short name").font(.headline).frame(width:116,alignment:.leading)
                    TextField(c.example,text:w.binding(\.name)).disabled(!b.editing.isEmpty)
                }
                Text(c.label).font(.headline)
                HStack{
                    if c == .key {
                        SecureField(c.hint,text:w.binding(\.secret))
                    }else{
                        TextField(c.hint,text:w.binding(\.value))
                        w.button(.choose)
                    }
                }
                HStack(spacing:10){
                    Text("$ "+c.usage(b.name)).font(.system(size:13,design:.monospaced)).lineLimit(1).foregroundStyle(.blue)
                    Spacer()
                    w.button(.clear)
                    w.button(.save)
                }.padding(.top,5)
            }
        }.padding(16).frame(maxWidth:.infinity,alignment:.leading).background(Color.secondary.opacity(0.075)).cornerRadius(11)
    }
}
