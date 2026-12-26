import PacificNativeKit
import Glibc
import Dispatch

// What is written in TextEdit is kept aside a moment later. If the desktop ends before it was saved, it comes back.
private let special=getenv("PACIFIC_OPEN_RECORDER") != nil || getenv("PACIFIC_OPEN_TERMINAL") != nil || prefs["openAssistant"]=="1" || prefs["openIcons"]=="1"
private let drafts=special ? nil:TextDrafts("/run/native-data")
private let draftQueue=DispatchQueue(label:"Pacific.drafts",qos:.utility)
private var draftSlots=[String:Int](),kept=[String:Int](),due=0.0

/// Looks with every picture whether a text has changed, and writes at most once in a second.
func keepDrafts(now:Bool=false) {
    guard let store=drafts else {return}
    let gone=kept.keys.filter{editors[$0]==nil}
    let changed=editors.filter{($0.value.modified ? $0.value.buffer.revision:-1) != kept[$0.key] ?? -1}
    if gone.isEmpty && changed.isEmpty {due=0;return}
    if !now {
        let time=frame_time()
        if due==0 {
            due=time+1
            draftQueue.asyncAfter(deadline:.now()+1.02){pixels_ready()}
            return
        }
        if time<due {return}
    }
    due=0
    func release(_ id:String) {
        if let slot=draftSlots.removeValue(forKey:id) {draftQueue.async{store.clear(slot)}}
    }
    for id in gone {kept[id]=nil;release(id)}
    for (id,editor) in changed {
        guard editor.modified else {kept[id] = -1;release(id);continue}
        kept[id]=editor.buffer.revision
        let used=Set(draftSlots.values)
        guard let slot=draftSlots[id] ?? (1...TextDrafts.slots).first(where:{!used.contains($0)}) else {continue}
        draftSlots[id]=slot
        let draft=TextDraft(title:editor.title,path:editor.path,location:editor.location,source:editor.source,
                            html:editor.mode != .text,saved:editor.saved,text:editor.serialized)
        draftQueue.async{_=store.write(draft,slot)}
    }
    if now {draftQueue.sync{}}
}
func restoreDrafts() {
    guard let store=drafts else {return}
    var open=0,files=[String]()
    for slot in 1...TextDrafts.slots {
        guard let (draft,tries)=store.read(slot) else {continue}
        if tries>0 {
            // The desktop ended while this text was being opened. Now it becomes a document and stays closed.
            var base=draft.title
            if NativeVolume.document(base),let dot=base.lastIndex(of:".") {base=String(base[..<dot])}
            let name=volume.unused(base+" (Recovered)"+(draft.html ? ".html":".txt"),in:"Documents",directory:false)
            if volume.save(draft.text,at:"Documents/"+name) {store.clear(slot);files.append(name)}
            continue
        }
        _=store.write(draft,slot,tries:1)
        let document=Editor(draft.text)
        document.title=draft.title;document.path=draft.path;document.location=draft.location;document.source=draft.source
        document.mode=draft.html ? .html:.text
        document.highlighting=NativeVolume.document(draft.title) && !draft.title.lowercased().hasSuffix(".txt")
        document.copyOnly=draft.path.isEmpty && !draft.source.isEmpty
        document.restoreSaved(draft.saved)
        draftSlots[showEditor(document)]=slot
        open+=1
    }
    if !files.isEmpty {refreshNativeFiles()}
    if open>0 {message=open==1 ? "Your unsaved text is open again.":"Your \(open) unsaved texts are open again."}
    else if let name=files.first {message="Your unsaved text is in Documents, as “"+name+"”."}
    else if getenv("PACIFIC_RESTARTED") != nil {message="Nautica OS Native ended unexpectedly and has started again."}
}
