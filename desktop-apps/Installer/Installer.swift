import AppKit
import SwiftUI
import Foundation
import PacificApp

@main struct Installer: ToolApplication {
    static let minimumSize = CGSize(width:680,height:520)
    static let windowSize = CGSize(width:830,height:625)
    static func makeModel() -> Review { Review() }
    static func content(_ window:WindowSession<Review>) -> some View { Packages(window:window) }
}

struct Package: Decodable, Sendable {
    let format,name,version,method,program,checksum,dependencies:String
    let files:[String]
}

struct Review: ToolModel {
    enum Action { case open, build, install, source, bundled, reveal }
    var selected:URL?, source:URL?, installed:URL?
    var package:Package?
    var status="Only standalone desktop apps can be imported."
    var working=false, page=ResultPage(size:45)
    let isolated=ProcessInfo.processInfo.environment["HOME"]=="/home/app"

    var commands:[AppCommand<Action>] {
        var items:[AppCommand<Action>]=[
            .init(.open,package==nil ? "Open Package…":"Open…",shortcut:"o",enabled:!working,primary:package==nil)]
        guard let p=package, selected != nil else {return items}
        if installed != nil {
            items.append(.init(.reveal,"Show in Finder",enabled:!working,primary:true))
            return items
        }
        if !isolated {
            items.append(source==nil ? .init(.source,"Choose Local Source…",enabled:!working):
                            .init(.bundled,"Use bundled executable",enabled:!working))
        }
        if p.format=="Pacific" && source==nil {
            items.append(.init(.install,"Install…",enabled:!isolated && !working,primary:true))
        } else {
            items.append(.init(.build,source==nil ? "Create .ppm…":"Build .ppm…",shortcut:"b",enabled:!working,primary:true))
        }
        return items
    }

    @MainActor static func read(_ file:URL, in window:WindowSession<Self>) {
        window.update { $0=Review() }
        inspect(file,in:window,build:nil)
    }

    @MainActor static func inspect(_ file:URL, in window:WindowSession<Self>, build:[String]?) {
        let message = build==nil ? "Inspecting launchers, files and package structure…":
            window.model.source==nil ? "Packaging the app…":"Compiling the selected source in an isolated build…"
        window.run(message, {
            if let build { _ = try runTool(build) }
            return try JSONDecoder().decode(Package.self,from:runTool(["inspect",file.path]))
        }) { model, record in
            model=Review()
            model.package=record; model.selected=file
            model.status=record.format=="Pacific" ? "Install only if you trust the original publisher.":"Review the files, then choose a destination for the .ppm package."
        }
    }

    @MainActor static func dispatch(_ action:Action, in window:WindowSession<Self>) {
        let model=window.model
        switch action {
        case .open:
            if let file=selectFile("Choose a desktop app package") { read(file,in:window) }
        case .source:
            if let url=selectFile("Choose your own single-file Swift, C++ or Rust program") {
                window.update { $0.source=url; $0.status="Build replaces the executable with your selected source." }
            }
        case .bundled: window.update { $0.source=nil; $0.status="Using the bundled executable." }
        case .reveal:
            if let installed=model.installed { NSWorkspace.shared.activateFileViewerSelecting([installed]) }
        case .build:
            guard let p=model.package,let file=model.selected,
                  let out=destination("Create a Pacific desktop package","Build",file.deletingLastPathComponent(),p.name+".ppm") else {return}
            inspect(out,in:window,build:["pack",file.path,p.checksum,out.path]+(model.source.map{[$0.path]} ?? []))
        case .install:
            guard !model.isolated,let p=model.package,let file=model.selected else {return}
            let alert=NSAlert()
            alert.messageText="Install \(p.name) for this account?"
            alert.informativeText="This adds a new app in Applications and a launcher. The publisher is unverified. Only install software you trust."
            alert.addButton(withTitle:"Install")
            alert.addButton(withTitle:"Cancel")
            guard alert.runModal() == .alertFirstButtonReturn else {return}
            window.run("Checking the selected file and installing…", { try runTool(["install",file.path,p.checksum]) }) { model,data in
                model.installed=URL(fileURLWithPath:String(decoding:data,as:UTF8.self))
                model.status="Installed \(p.name) in Applications. The app has not been opened."
            }
        }
    }
}

struct Packages: View {
    let window:WindowSession<Review>
    var body:some View {
        let model=window.model
        let working=model.working
        VStack(alignment:.leading,spacing:14){
            HStack{
                Image(systemName:"shippingbox.fill").font(.title).foregroundStyle(.blue)
                Text("Pacific Installer").font(.title2)
                Spacer()
                if working {ProgressView().controlSize(.small)}
                window.button(.open).accessibilityHint("Inspect a package before installing it")
                window.button(.build)
                window.button(.install)
                window.button(.reveal)
            }
            Divider()
            if let p=model.package,let file=model.selected {
                HStack{
                    VStack(alignment:.leading,spacing:5){
                        Text(p.name).font(.title).lineLimit(1)
                        Text("\(p.format)   ·   \(p.version)   ·   \(p.files.count) files").foregroundStyle(.secondary)
                    }
                    Spacer()
                    Text(p.method).font(.headline)
                }
                Text(file.lastPathComponent).font(.caption).lineLimit(1)
                Text("Executable    \(p.program)").lineLimit(1)
                Text(p.dependencies.isEmpty ? "Dependencies have not been verified.":"Declared dependencies    "+p.dependencies).foregroundStyle(.secondary).lineLimit(2)
                Text("SHA-256    "+p.checksum).font(.system(size:11,design:.monospaced)).lineLimit(1)
                if model.isolated {
                    Text("This isolated window cannot install to your account. Use ppm in a host Terminal to install a reviewed package.").foregroundStyle(.secondary).fixedSize(horizontal:false,vertical:true)
                } else if model.installed==nil {
                    HStack{
                        if let source=model.source {Text(source.lastPathComponent).lineLimit(1)}
                        else {Text("Optional replacement program").foregroundStyle(.secondary)}
                        Spacer()
                        window.button(.bundled)
                        window.button(.source)
                    }
                }
                Divider()
                window.results("Filter package files",items:p.files,page:\.page,
                               matching:{$0.localizedCaseInsensitiveContains($1)}) { visible in
                    ScrollView {
                        VStack(alignment:.leading,spacing:8) {
                            ForEach(Array(visible),id:\.self) { path in
                                HStack { Image(systemName:"doc").foregroundStyle(.secondary); Text(path).lineLimit(1).truncationMode(.middle); Spacer() }
                            }
                        }.frame(maxWidth:.infinity,alignment:.leading)
                    }.frame(maxHeight:.infinity)
                }
            } else {
                Spacer()
                VStack(spacing:14){
                    Image(systemName:"shippingbox").font(.system(size:56)).foregroundStyle(.blue)
                    Text("Drop a desktop package here").font(.title)
                    Text("Debian    ·    RPM    ·    Pacman    ·    Pacific .ppm").foregroundStyle(.secondary)
                    Text("Review files, build a .ppm or install to your Applications folder.").font(.callout)
                    Text("System files, services and package scripts stay out of the installation.").font(.caption).foregroundStyle(.secondary)
                }.frame(maxWidth:.infinity)
                Spacer()
            }
            Divider()
            PacificStatus(model.status,lines:3).fixedSize(horizontal:false,vertical:true)
        }.padding(24).disabled(working)
        .dropDestination(for:URL.self){urls,_ in window.accept(urls)}
    }
}
