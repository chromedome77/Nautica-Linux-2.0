import PacificNativeKit

/// Keep the page around the editable text. Clipboard and rich-text fragments stay independent.
struct EditorPage {
    let header:String
    static let footer="\n</body>\n</html>"
    private static let start="<!DOCTYPE html>\n<html>\n<head>\n"
    private static let boundary="</head>\n<body>\n"

    init(title:String,mono:Bool) {
        let name=RichText.encode(TextBuffer(title))
        let font=mono ? " font-family: monospace;":""
        header=Self.start+"""
          <meta charset="utf-8">
          <meta name="viewport" content="width=device-width, initial-scale=1">
          <title>\(name)</title>
          <style>body { white-space: pre-wrap;\(font) }</style>

        """+Self.boundary
    }
    // Only split the Editor's own frame. Never discard unfamiliar markup during a mode change.
    init?(_ source:String) {
        guard source.hasPrefix(Self.start),source.hasSuffix(Self.footer),
              let split=source.firstRange(of:Self.boundary),split.upperBound<=source.index(source.endIndex,offsetBy:-Self.footer.count)
        else {return nil}
        header=String(source[..<split.upperBound])
    }
    func body(_ source:String)->String {String(source.dropFirst(header.count).dropLast(Self.footer.count))}
    func encode(_ buffer:TextBuffer)->String {
        header+RichText.encode(buffer).replacing("<br>",with:"\n")+Self.footer
    }
    static func isDocument(_ source:String)->Bool {
        let start=source.drop(while:{$0.isWhitespace}).prefix(14).lowercased()
        return start.hasPrefix("<!doctype") || start.hasPrefix("<html") || start.hasPrefix("<body")
    }
    static func decode(_ source:String)->TextBuffer? {
        RichText.decode(EditorPage(source)?.body(source) ?? source)
    }
}

extension Editor {
    // Old Editor drafts and saved fragments have no head. Keep the original source one Undo away.
    func completePage() {
        let source=buffer.text
        guard !EditorPage.isDocument(source),RichText.decode(source) != nil else {return}
        let page=EditorPage(title:title,mono:false)
        let anchor=buffer.anchor,caret=buffer.caret
        guard buffer.replace([0..<buffer.chars.count],with:page.header+source+EditorPage.footer) else {
            complain("HTML source exceeds 256 KiB.");return
        }
        buffer.move(page.header.count+anchor)
        buffer.move(page.header.count+caret,extend:true)
        reveal=true
    }
}
