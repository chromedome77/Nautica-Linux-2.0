import PacificNativeKit

private let versions=EditorBackups("/run/native-data")

extension Editor {
    func checkpoint()->Bool {
        var item=TextDraft(title:title,path:path,location:location,source:source,
                           html:mode != .text,saved:"",text:serialized)
        item.rich=mode == .rich;item.caret=buffer.caret
        guard versions?.save(item)==true else {return false}
        hasDraftBackup=true;return true
    }
    func carryBackup(to key:String,title name:String) {
        guard key != source,hasDraftBackup || !source.isEmpty,var item=versions?.previous(source:source,title:title) else {return}
        item.source=key;item.title=name
        if versions?.save(item) != true {complain("The backup is still under the original name.")}
    }
    func recover(_ previous:Bool) {
        guard webView==nil else {return}
        let text:String,caret:Int
        if previous {
            guard hasDraftBackup || !source.isEmpty,let backup=versions?.previous(source:source,title:title) else {
                complain("No previous AI edit for this document.");return
            }
            guard backup.rich==(mode == .rich),backup.html==(mode != .text) else {
                complain("Switch back to the original document format first.");return
            }
            text=backup.text;caret=backup.caret ?? 0
        } else {text=saved;caret=buffer.caret}
        guard text != serialized else {complain("This version is already open.");return}
        let prior=mode == .rich ? EditorPage.decode(text):TextBuffer(text)
        guard let prior else {complain("Switch to HTML to restore this version.");return}
        let selection=buffer.selection
        buffer.select(0..<buffer.chars.count)
        guard buffer.insert(prior.text,styles:prior.styles) else {
            buffer.select(selection);complain("Couldn’t restore this version.");return
        }
        buffer.move(caret);reveal=true;findBar?.dismiss();dirty()
    }
}
