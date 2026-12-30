import PacificNativeKit
import Glibc
import Dispatch

private let special=getenv("PACIFIC_OPEN_RECORDER") != nil || getenv("PACIFIC_OPEN_TERMINAL") != nil || prefs["openAssistant"]=="1" || prefs["openIcons"]=="1"
private let drafts=special ? nil:TextDrafts("/run/native-data")
private let writer=DispatchQueue(label:"Pacific.drafts",qos:.utility)
private var reserved=Set<Int>(),due=0.0

struct DraftRow {
    let title,preview,source,kind:String
    let updated:Int
    init(_ draft:TextDraft,at time:Int) {
        title=draft.title;source=draft.source;updated=time
        kind=draft.rich ? "Rich":draft.html ? "HTML":Markdown.matches(title) ? "Markdown":SourceCode.language(source) ?? SourceCode.language(title) ?? "Text"
        let body=draft.rich ? RichText.decode(draft.text)?.text ?? draft.text:draft.text
        preview=body.prefix(120).split(whereSeparator:\.isWhitespace).joined(separator:" ")
    }
}
private(set) var draftRows=[Int:DraftRow]()
private(set) var draftOrder=[Int]()
private func catalog(_ slot:Int,_ draft:TextDraft?) {
    draftOrder.removeAll{$0==slot}
    if let draft {
        draftRows[slot]=DraftRow(draft,at:time(nil))
        draftOrder.insert(slot,at:0)
    } else {draftRows[slot]=nil;reserved.remove(slot)}
}
private func freeSlot()->Int? {(1...TextDrafts.slots).first{!reserved.contains($0)}}

private struct Stamp:Equatable {
    let buffer:ObjectIdentifier,revision:Int,mode:EditorMode,title,source:String
    init(_ e:Editor) {
        buffer=ObjectIdentifier(e.buffer);revision=e.buffer.revision;mode=e.mode
        title=e.title;source=e.source
    }
}

private final class Write:@unchecked Sendable {
    let slot:Int,draft:TextDraft?
    private let ready=DispatchSemaphore(value:0)
    private var success=false
    init(_ store:TextDrafts,_ slot:Int,_ draft:TextDraft?) {
        self.slot=slot;self.draft=draft
        writer.async { [self] in
            success=draft.map{store.write($0,slot)} ?? store.clear(slot)
            if let draft,access("/run/health/request",F_OK)==0 {
                let verified=success && store.read(slot)?.draft==draft
                _=sendRecord("health",verified ? "editor verified":"editor failed")
            }
            ready.signal();pixels_ready()
        }
    }
    func result(wait:Bool)->Bool? {
        ready.wait(timeout:wait ? .distantFuture:.now()) == .success ? success:nil
    }
}

/// Only the UI thread publishes a completed write. A close or an explicit drawer action
/// drains that document's pending operation before changing its file or reusing its slot.
final class DraftState {
    fileprivate var slot:Int?
    private var last:Stamp?,job:Write?
    private(set) var failed=false
    func status(_ e:Editor)->String {
        if failed {return "Draft not saved"}
        return job != nil || last != Stamp(e) ? "Saving…":"Draft saved"
    }
    var number:Int? {slot}
    private func finish(wait:Bool) {
        guard let job,let ok=job.result(wait:wait) else {return}
        self.job=nil;failed = !ok
        if ok {
            catalog(job.slot,job.draft)
            if job.draft==nil {slot=nil}
        } else {complain("Couldn’t store the draft. Keep it open or use Save As.")}
    }
    fileprivate func needsWrite(_ e:Editor)->Bool {
        finish(wait:false)
        guard job==nil else {return false}
        return e.modified ? last != Stamp(e):slot != nil && last != nil
    }
    @discardableResult func save(_ e:Editor,closing:Bool)->Bool {
        finish(wait:true)
        guard e.modified || slot != nil else {last=nil;failed=false;return true}
        guard let store=drafts,let n=slot ?? freeSlot() else {
            failed=true;last=Stamp(e)
            _=sendRecord("health","editor failed")
            complain(drafts==nil ? "Draft storage is unavailable. Use Save As to keep this text.":"Draft storage is full. Save a file or remove an old draft.")
            return false
        }
        var snapshot:TextDraft?
        if e.modified {
            var item=TextDraft(title:e.title,path:e.path,location:e.location,source:e.source,
                               html:e.mode != .text,saved:e.saved,text:e.serialized)
            item.rich=e.mode == .rich;item.closed=closing;item.caret=e.buffer.caret
            snapshot=item
        }
        reserved.insert(n);slot=n;last=snapshot==nil ? nil:Stamp(e)
        job=Write(store,n,snapshot)
        if closing {finish(wait:true)}
        return !failed
    }
    fileprivate func discard() {
        finish(wait:true)
        if let slot,!erase(slot) {return}
        slot=nil;last=nil;failed=false
    }
    fileprivate func restored(_ n:Int,_ e:Editor) {slot=n;last=Stamp(e)}
    fileprivate func flush() {finish(wait:true)}
}

@discardableResult func keepDrafts(now:Bool=false)->Bool {
    if now {
        var ok=true
        for e in editors.values where !e.draft.save(e,closing:true) {ok=false}
        return ok
    }
    let changed=editors.values.filter{$0.draft.needsWrite($0)}
    if changed.isEmpty {due=0;return true}
    let time=frame_time()
    if due==0 {due=time+1}
    if time<due {pulse_at(due);return true}
    due=0
    for e in changed {e.draft.save(e,closing:false)}
    return true
}

private func restoredEditor(_ item:TextDraft,_ slot:Int)->Editor {
    let e=Editor(item.text)
    e.source=item.source;e.title=item.title;e.path=item.path;e.location=item.location
    e.mode=item.html ? .html:.text
    if item.rich {e.changeMode(.rich)}
    e.markdown?.reading=false
    e.highlighting=e.code || NativeVolume.document(item.title) && !item.title.lowercased().hasSuffix(".txt")
    e.restoreSaved(item.saved,count:item.saved.count)
    e.buffer.move(item.caret ?? e.buffer.chars.count)
    e.reveal=true
    e.hasDraftBackup=true
    e.draft.restored(slot,e)
    _=sendRecord("health","editor restored")
    return e
}

func restoreDrafts() {
    guard let store=drafts else {return}
    let files=store.occupied()
    reserved=Set(files.keys)
    var opened=0
    for n in files.keys.sorted(by:{(files[$0]!, $0) > (files[$1]!, $1)}) {
        guard let (item,tries)=store.read(n) else {continue}
        draftRows[n]=DraftRow(item,at:files[n]!)
        draftOrder.append(n)
        // A crash while reopening a document leaves it in the drawer for manual recovery.
        guard safeMode==nil,!item.closed,tries==0,editors.count<16,store.write(item,n,tries:1) else {continue}
        let e=restoredEditor(item,n)
        _=showEditor(e);opened+=1
        e.draft.save(e,closing:false)
    }
    if opened>0 {message=opened==1 ? "Your draft is open again.":"Your \(opened) drafts are open again."}
    else if getenv("PACIFIC_RESTARTED") != nil {message="Nautica OS Native ended unexpectedly and has started again."}
}

private func opened(_ n:Int)->String? {editors.first{$0.value.draft.number==n}?.key}
private func erase(_ n:Int)->Bool {
    guard let store=drafts,writer.sync(execute:{store.clear(n)}) else {complain("Couldn’t delete the draft.");return false}
    catalog(n,nil);return true
}

func resumeFileDraft(_ key:String)->Bool {
    guard !key.isEmpty,let n=draftOrder.first(where:{draftRows[$0]?.source==key}) else {return false}
    if SourceCode.language(key) != nil,let current=documentText(key),let draft=drafts?.read(n)?.draft,
       !current.utf8.elementsEqual(draft.saved.utf8) {
        complain("The file changed on disk. Your earlier edits are still in Drafts.")
        return false
    }
    openDraft(n,in:nil);return true
}

func openDraft(_ n:Int?,in window:String?) {
    if let n,let id=opened(n) {openPage(id);return}
    let document:Editor
    if let n {
        guard let item=drafts?.read(n)?.draft else {complain("Couldn’t read this draft.");return}
        document=restoredEditor(item,n)
    } else {document=Editor();document.title=unusedDraftTitle()}
    if let window,let old=editors[window] {
        guard old.draft.save(old,closing:true) else {return}
        document.drawer.visible = !old.drawer.overlay
        document.drawer.scroll=0
        editors[window]=document;openPage(window)
    } else {
        guard editors.count<16 else {complain("Close an Editor window before opening another.");return}
        _=showEditor(document)
    }
    if n != nil {document.draft.save(document,closing:false)}
}

func unusedDraftTitle()->String {
    let taken=Set(draftRows.values.map(\.title)+editors.values.map(\.title))
    var name="Untitled",i=1
    while taken.contains(name) {i+=1;name="Untitled "+String(i)}
    return name
}

func renameDraft(_ slot:Int) {
    guard let item=draftRows[slot],let store=drafts else {return}
    showPrompt("Rename Draft",item.source.isEmpty ? "Choose a name for this draft.":"The original file keeps its name.","Rename",item.title,label:"Name"){name in
        guard NativeVolume.valid(name) else {return "Choose a valid draft name."}
        let active=opened(slot).flatMap{editors[$0]}
        active?.draft.flush()
        guard var draft=store.read(slot)?.draft,active==nil || active?.draft.number==slot else {return "This draft is no longer available."}
        draft.title=name
        guard writer.sync(execute:{store.write(draft,slot)}) else {return "Couldn’t rename the draft."}
        active?.title=name
        catalog(slot,draft);return nil
    }
}

func duplicateDraft(_ slot:Int) {
    guard let store=drafts,let number=freeSlot() else {complain("Draft storage is unavailable or full.");return}
    if let key=opened(slot),let e=editors[key] {e.draft.save(e,closing:false);e.draft.flush();if e.draft.failed {return}}
    guard var copy=store.read(slot)?.draft else {complain("Couldn’t read this draft.");return}
    copy.source="";copy.path="";copy.location="Documents";copy.saved="";copy.closed=true
    copy.title=String(copy.title.prefix(48))+" copy"
    guard writer.sync(execute:{store.write(copy,number)}) else {complain("Couldn’t duplicate the draft.");return}
    reserved.insert(number);catalog(number,copy)
}

func deleteDraft(_ n:Int) {
    guard let item=draftRows[n] else {return}
    let window=opened(n)
    let original=window.flatMap{editors[$0]}
    let stamp=original.map(Stamp.init)
    ask("Delete “"+gpu.fitted(item.title,180,13)+"”?", "This deletes the draft permanently. Any original file stays on disk.",["Delete","Cancel"],destroys:true){answer,_ in
        guard answer==0 else {return}
        let active=opened(n).flatMap{editors[$0]}
        guard original===active,stamp==active.map(Stamp.init),draftRows[n]?.title==item.title else {
            complain("The draft changed. Review it before deleting.");return
        }
        guard let id=window,let e=original else {_=erase(n);return}
        e.draft.discard()
        guard e.draft.number==nil else {return}
        let blank=Editor();blank.title=unusedDraftTitle()
        blank.drawer.visible=true
        editors[id]=blank
        if page==id {editor=blank}
    }
}
