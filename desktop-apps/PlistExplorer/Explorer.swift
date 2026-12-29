import Foundation
import AppKit
import SwiftUI
import PacificApp

@main struct Explorer: ToolApplication {
    static let minimumSize = CGSize(width:790,height:535)
    static let windowSize = CGSize(width:968,height:680)
    static var credits:String {product.developer+"\nProperty list support by libplist"}
    static func makeModel()->Document {Document()}
    static func content(_ window:WindowSession<Document>)->some View {Browser(window:window)}
    static func canClose(_ window:WindowSession<Document>)->Bool {window.model.canDiscard()}
}

struct Entry:Codable,Sendable,Equatable {
    var key:String,kind:String,value:String,depth:Int
    var group:Bool {kind=="Dictionary" || kind=="Array"}
}
struct Tree:Codable,Sendable {
    var binary=false,digest=""
    var rows=[Entry(key:"Root",kind:"Dictionary",value:"",depth:0)]
    func end(_ i:Int)->Int {
        var next=i+1
        while next<rows.count && rows[next].depth>rows[i].depth {next+=1}
        return next
    }
    func parent(_ i:Int)->Int? {
        guard i>0 else {return nil}
        return rows[..<i].lastIndex{$0.depth<rows[i].depth}
    }
    func children(_ i:Int)->[Int] {
        var result=[Int](),n=i+1
        while n<rows.count && rows[n].depth>rows[i].depth {result.append(n);n=end(n)}
        return result
    }
    mutating func relabel(_ i:Int) {
        if rows[i].kind=="Array" {for (n,j) in children(i).enumerated() {rows[j].key=String(n)}}
    }
}

struct Document:ToolModel {
    enum Action {case open,save,copy,add,remove,apply,undo,format,expand}
    static let kinds=["String","Boolean","Integer","Real","Date","Data","Dictionary","Array"]
    var file:URL?,tree=Tree(),working=false,dirty=false
    var history=[Tree](),selected=0,closed=Set<Int>(),page=ResultPage(size:65)
    var draft=Tree().rows[0]
    var status="Choose a property list or add a key to this dictionary."
    var current:Entry {tree.rows[selected]}
    var pending:Bool {draft != current}
    var name:String {file?.lastPathComponent ?? "Untitled.plist"}
    var rename:Bool {tree.parent(selected).map{tree.rows[$0].kind=="Dictionary"} ?? false}
    var commands:[AppCommand<Action>] {
        let active = !working
        return [.init(.open,"Open…",shortcut:"o",enabled:active,primary:!dirty && !pending),
                .init(.save,file==nil ? "Save…":"Save",shortcut:"s",enabled:active && !pending && (dirty || file==nil),primary:dirty && !pending),
                .init(.copy,"Save As…",shortcut:"s",shifted:true,enabled:active && !pending),
                .init(.format,tree.binary ? "Binary":"XML",enabled:active && !pending),
                .init(.add,"Add",shortcut:"i",enabled:active && !pending && (selected>0 || current.group)),
                .init(.remove,"Remove",enabled:active && !pending && selected>0),
                .init(.apply,"Apply",shortcut:"e",enabled:active && pending,primary:pending),
                .init(.undo,pending ? "Revert":"Undo",shortcut:"u",enabled:active && (pending || !history.isEmpty)),
                .init(.expand,closed.isEmpty ? "Collapse":"Expand",enabled:active)]
    }
    mutating func remember(){
        if history.count>=20 || tree.rows.count>3000 {history.removeAll()}
        history.append(tree);dirty=true
    }
    mutating func select(_ i:Int){selected=i;draft=current}
    @MainActor func canDiscard()->Bool {
        if working {return false}
        if !pending && !dirty {return true}
        let alert=NSAlert()
        alert.messageText="Discard changes to "+name+"?"
        alert.informativeText="Your edits have not been saved."
        alert.addButton(withTitle:"Cancel")
        alert.addButton(withTitle:"Discard")
        return alert.runModal() == .alertSecondButtonReturn
    }
    @MainActor static func read(_ url:URL,in window:WindowSession<Self>){
        guard window.model.canDiscard() else {return}
        window.run("Reading property list…",{
            try JSONDecoder().decode(Tree.self,from:runTool(["read",url.path]))
        }) {model,tree in
            model=Document(file:url,tree:tree)
            model.select(0)
            model.status="Select an item to edit. Click the arrow to show its children."
        }
    }
    @MainActor static func dispatch(_ action:Action,in window:WindowSession<Self>){
        let m=window.model,i=m.selected
        switch action {
        case .open:
            if let url=selectFile("Open Property List") {read(url,in:window)}
        case .copy,.save:
            let copy=action == .copy || m.file==nil
            let folder=m.file?.deletingLastPathComponent() ?? FileManager.default.homeDirectoryForCurrentUser
            let name=m.file?.deletingPathExtension().lastPathComponent.appending(" copy.plist") ?? "Untitled.plist"
            guard let out=copy ? destination("Save Property List","Save",folder,name):m.file else {return}
            let tree=m.tree
            window.run("Validating and saving…",{
                var writing=tree
                if copy {writing.digest=""}
                return try JSONDecoder().decode(Tree.self,from:runTool(["save",out.path],input:JSONEncoder().encode(writing)))
            }) {model,verified in
                model.tree=verified;model.file=out;model.dirty=false;model.history=[];model.select(i)
                model.status="Saved and verified "+out.lastPathComponent
            }
        case .format:window.update{$0.remember();$0.tree.binary.toggle();$0.status="Save to write this format."}
        case .expand:window.update { model in
            model.closed=model.closed.isEmpty ? Set(model.tree.rows.indices.filter{model.tree.rows[$0].group && $0 != 0}):[]
        }
        case .apply:
            if m.current.group && m.draft.kind != m.current.kind && m.tree.end(i)>i+1 {
                window.update{$0.status="Remove child items before changing a container’s type."};return
            }
            if m.rename,let parent=m.tree.parent(i),m.tree.children(parent).contains(where:{$0 != i && m.tree.rows[$0].key==m.draft.key}) {
                window.update{$0.status="This dictionary already contains that key."};return
            }
            window.update {model in
                model.remember();model.tree.rows[i]=model.draft
                if model.draft.group {model.tree.rows[i].value=""}
                model.select(i);model.status="Edited in memory. Save to write to disk."
            }
        case .undo:window.update {model in
            if !model.pending,let old=model.history.popLast(){model.tree=old;model.closed=[];model.select(0)}
            model.draft=model.current;model.status="Edit reverted."
        }
        case .add:
            let parent=m.current.group ? i:(m.tree.parent(i) ?? 0)
            let position=m.current.group ? m.tree.end(i):i+1
            let keys=Set(m.tree.children(parent).map{m.tree.rows[$0].key})
            var key="New item",n=1
            while keys.contains(key){n+=1;key="New item "+String(n)}
            window.update {model in
                model.remember();model.closed=[];model.page=ResultPage(size:65)
                model.tree.rows.insert(Entry(key:key,kind:"String",value:"",depth:m.tree.rows[parent].depth+1),at:position)
                model.tree.relabel(parent);model.select(position)
                model.status="Edit the new item below."
            }
        case .remove:
            guard let parent=m.tree.parent(i) else {return}
            window.update {model in
                model.remember();model.closed=[];model.tree.rows.removeSubrange(i..<model.tree.end(i))
                model.tree.relabel(parent);model.select(parent);model.status="Removed. Undo restores the item."
            }
        }
    }
}
