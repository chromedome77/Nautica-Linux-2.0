import PacificNativeKit
import FoundationEssentials

// Drag and drop for the whole desktop. A drag carries files or text (FileDrag). Wherever it goes, one function says what the
// place under the pointer would do with it: folders in FileWork.swift, apps here, one line each. No answer: nothing happens there.

/// The text files among them. Folders, pictures and files of the other variant have no text here.
private func texts(_ drag:FileDrag)->[String] {
    drag.paths.map{"local:"+$0}.filter{localPhotos[$0]==nil && itemInfo[$0] != nil && !isExtension($0) && !isForeign($0) && !OtherPlace.has(String($0.dropFirst(6)))}
}
private func photo(_ drag:FileDrag)->String? {
    drag.paths.count==1 && !drag.paths[0].hasPrefix("Trash/") && localPhotos["local:"+drag.paths[0]] != nil && !OtherPlace.has(drag.paths[0]) ? drag.paths[0]:nil
}
private func words(_ drag:FileDrag)->String? {
    if !drag.text.isEmpty {return drag.text}
    let parts=texts(drag).compactMap(documentText)
    return parts.isEmpty ? nil:parts.joined(separator:"\n")
}

var pictureDropZone:Box?
private func settingsPictureDrop(_ drag:FileDrag)->DropArea? {
    guard let box=pictureDropZone,box.has(pointerX,pointerY),activeFileSheet==nil,!asking,
          drag.paths.count==1,let path=drag.paths.first,!inTrash(path),!drag.fixed else {return nil}
    let apply:(String)->String?
    switch pane {
    case "energy" where NativeVolume.image(path):apply=importLockImage
    case "logo" where canBeLogo(path) && !OtherPlace.has(path):apply=importLogo
    default:return nil
    }
    return DropArea(box:box,folder:"",radius:10,window:"settings",tab:nil){
        focus("settings")
        if let problem=apply(path) {complain(problem)}
    }
}

/// What a window of an app does with it.
func windowDrop(_ id:String,_ drag:FileDrag)->DropArea? {
    guard !drag.fixed,let frame=windowBox(id) else {return nil}
    if let v=drag.visitor,appID(id) != "preview" {return visitorDrag(v,appID(id)).flatMap{windowDrop(id,$0)}}
    func whole(_ take:@escaping ()->Void)->DropArea {DropArea(box:frame.inset(2),folder:"",radius:Metric.windowRadius-2,window:id,tab:nil,take:{openPage(id);take()})}
    switch appID(id) {
    case "player" where drag.paths.count==1 && playerAccepts(drag.paths[0]):return whole{playInPlayer(drag.paths[0])}
    case "iconpreview":return iconArtworkDrop(drag)
    case "settings":return settingsPictureDrop(drag) ?? dockArtworkDrop(drag)
    case "textedit" where drag.text.isEmpty:
        let files=texts(drag)
        return files.isEmpty ? nil:whole{for file in files {editDocument(file)}}
    case "textedit","stickies":
        guard stickies[id]?.note.collapsed != true,let target=editors[id] ?? stickies[id]?.editor,!target.reading,
              target.webView==nil,drag.text.isEmpty ? !texts(drag).isEmpty:target.area.inset(-10).has(pointerX,pointerY) else {return nil}
        let at=target.place(pointerX,pointerY)
        return DropArea(box:target.mark(at),folder:"",radius:0,window:id,tab:nil,line:true){
            openPage(id)
            target.receive(drag,words(drag) ?? "",at:at,same:drag.from==id)
        }
    case "terminal":
        guard !drag.text.isEmpty || terminalFilePaths(drag.paths) != nil else {return nil}
        return whole{
            let pasted=drag.text.isEmpty ? terminalPasteFiles(drag.paths):terminalPaste(drag.text)
            if !pasted {complain("The Terminal can’t take this now.")}
        }
    case "assistant":
        if !drag.paths.isEmpty {return whole{attachAI(drag.paths)}}
        return drag.text.isEmpty ? nil:whole{assistantTake(drag.text)}
    case "preview":
        if drag.visitor?.picture==true {return whole{}}
        return photo(drag).map{path in whole{previewFile(path)}}
    default:return nil
    }
}
/// An app's icon in the Dock opens it.
func dockDrop(_ drag:FileDrag)->DropArea? {
    guard !drag.fixed,let (box,id)=dockItems.last(where:{$0.0.has(pointerX,pointerY)}) else {return nil}
    let take:()->Void
    if id=="files",drag.visitor?.offersFile==true {
        return DropArea(box:box,folder:"",radius:9,window:"dock",tab:nil,app:id)
    }
    if let v=drag.visitor,id != "preview" {return visitorDrag(v,id).flatMap(dockDrop)}
    switch id {
    case "player" where drag.paths.count==1 && playerAccepts(drag.paths[0]):take={playInPlayer(drag.paths[0])}
    case "files" where drag.paths.count==1 && indexByFolder[drag.paths[0]] != nil:take={navigate(drag.paths[0])}
    case "textedit" where !drag.text.isEmpty:take={editDocument();editor.insert(drag.text)}
    case "textedit" where !texts(drag).isEmpty:take={for file in texts(drag) {editDocument(file)}}
    case "stickies" where !drag.text.isEmpty || !texts(drag).isEmpty:
        take={
            guard let text=words(drag) else {return}
            let before=page
            newSticky()
            if page != before {stickies[page]?.insert(text);stickies[page]?.save()}
        }
    case "assistant" where !drag.paths.isEmpty:take={openPage("assistant");attachAI(drag.paths)}
    case "assistant" where !drag.text.isEmpty || !texts(drag).isEmpty:take={openPage("assistant");assistantTake(words(drag) ?? "")}
    case "terminal" where drag.paths.count==1 && terminalFolder(drag.paths[0]):take={newTerminal(at:drag.paths[0])}
    case "preview" where drag.visitor?.picture==true:take={}
    case "preview" where photo(drag) != nil:take={previewFile(drag.paths[0])}
    default:return nil
    }
    return DropArea(box:box,folder:"",radius:9,window:"dock",tab:nil,app:id,take:take)
}
/// Text that lands on a folder becomes a document, named after its first words.
func saveClipping(_ text:String,in folder:String,name given:String?=nil) {
    let first=given ?? text.split(whereSeparator:\.isNewline).first.map(String.init) ?? ""
    let name=first.filter{$0.isLetter || $0.isNumber || $0==" " || (given != nil && ".-".contains($0))}.split(separator:" ").prefix(5).joined(separator:" ").prefix(40)
    let path=folder+"/"+volume.unused((name.isEmpty ? "Text":String(name))+".txt",in:folder)
    if volume.save(text,at:path) {newFile(path,"Drop")} else {complain("The text can’t be saved here.")}
}

extension Editor {
    /// The place in the text under the pointer.
    func place(_ x:Int,_ y:Int)->Int {position(offset+Int((Double(y-area.y)/Double(rowHeight)).rounded(.down)),x-area.x)}
    func mark(_ at:Int)->Box {
        guard !rows.isEmpty,advances.indices.contains(at) else {return Box(area.x,area.y,2,rowHeight)}
        let row=line(at:at)
        return Box(area.x+advances[at]-advances[rows[row].lowerBound]-1,area.y+(row-offset)*rowHeight,2,rowHeight).intersection(area.inset(-2))
    }
    /// A press on chosen text holds it. It is dragged, or the cursor goes there on release.
    func lift(_ window:String)->Bool {
        let chosen=buffer.selection,at=place(pointerX,pointerY)
        guard !chosen.isEmpty,shift_pressed()==0,area.has(pointerX,pointerY),chosen.contains(at),
              frame_time()-lastDown>=0.38 else {return false}
        fileDrag=FileDrag(paths:[],lead:"",x:pointerX,y:pointerY,text:buffer.selected,styles:Array(buffer.styles[chosen]),from:window,range:chosen)
        return true
    }
    /// Within one document text moves, or is copied with ⌥. Between two it is always copied, as on a Mac.
    func receive(_ drag:FileDrag,_ text:String,at:Int,same:Bool) {
        if same,!dragCopies,buffer.selection==drag.range {buffer.shift(drag.range,to:at)}
        else {
            if same && drag.range.contains(at) && at != drag.range.lowerBound {return}
            if let admits=admits,!admits(text) {return}
            buffer.move(at)
            let marks=drag.styles.count==text.count ? drag.styles:nil
            if buffer.insert(text,styles:marks) {buffer.select(at..<min(buffer.chars.count,at+text.count))}
            else {complain("Editor supports documents up to 256 KiB.")}
        }
        reveal=true;dirty()
    }
}
