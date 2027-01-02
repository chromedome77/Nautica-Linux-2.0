/// A UTF-8 document with optional inline styles. Positions are grapheme offsets. Undo records
/// keep only the changed ranges, so typing does not retain whole document copies.
public final class TextBuffer {
    private struct Edit {
        let start:Int, removed:[Character]
        var inserted:[Character]
        let before:[UInt8]
        var after:[UInt8]
    }
    public private(set) var styles=[UInt8]()
    public private(set) var chars=[Character]()
    public private(set) var changeStart=0
    public private(set) var caret=0, anchor=0, revision=0
    private var undoStack=[Edit](),redoStack=[Edit]()
    private var grouping=false,bytes=0
    private var typing:UInt8?
    public var canUndo:Bool {!undoStack.isEmpty}
    public var canRedo:Bool {!redoStack.isEmpty}
    public var selection:Range<Int> {min(anchor,caret)..<max(anchor,caret)}
    public var selected:String {String(chars[selection])}
    public var text:String {String(chars)}
    public init(_ text:String="",styles:[UInt8]=[]) {
        chars=Array(text)
        self.styles=styles.count==chars.count ? styles:Array(repeating:0,count:chars.count)
        bytes=text.utf8.count
    }
    public func breakGroup() {grouping=false}
    public func move(_ to:Int,extend:Bool=false) {
        typing=nil
        caret=max(0,min(chars.count,to))
        if !extend {anchor=caret}
        grouping=false
    }
    public func select(_ range:Range<Int>) {
        move(range.lowerBound);move(range.upperBound,extend:true)
    }
    public func selectWord(_ pos:Int) {
        var start=min(chars.count,max(pos,0)),end=start
        while start>0 && !chars[start-1].isWhitespace {start-=1}
        while end<chars.count && !chars[end].isWhitespace {end+=1}
        select(start..<end)
    }
    private func apply(_ edit:Edit) {
        styles.replaceSubrange(edit.start..<(edit.start+edit.removed.count),with:edit.after)
        chars.replaceSubrange(edit.start..<(edit.start+edit.removed.count),with:edit.inserted)
        bytes+=String(edit.inserted).utf8.count-String(edit.removed).utf8.count
        changeStart=edit.start
        revision+=1
        move(edit.start+edit.inserted.count)
    }
    /// Preserve inline marks on an unchanged prefix and suffix of a suggested edit.
    public func replaceSelection(_ value:String)->Bool {
        replace([selection],with:value)
    }
    /// Sorted, disjoint matches become one edit. Check the complete size before expanding a repeated replacement.
    @discardableResult public func replace(_ matches:[Range<Int>],with value:String,rich:Bool=false)->Bool {
        guard let first=matches.first,let last=matches.last else {return true}
        let size=value.utf8.count
        guard size<=NativeVolume.limit,!value.utf8.contains(0) else {return false}
        var end=0,remaining=bytes
        for range in matches {
            guard range.lowerBound>=end,range.upperBound<=chars.count else {return false}
            if range.isEmpty {return matches.count==1 && range==selection && insert(value)}
            end=range.upperBound
            for i in range {remaining-=chars[i].utf8.count}
        }
        guard size<=(NativeVolume.limit-remaining)/matches.count else {return false}
        let span=first.lowerBound..<last.upperBound,next=Array(value)
        var content=[Character](),marks=[UInt8]()
        end=span.lowerBound
        for range in matches {
            content+=chars[end..<range.lowerBound]
            marks+=styles[end..<range.lowerBound]
            content+=next
            let count=min(range.count,next.count),original=styles[range]
            var left=0,right=0
            while left<count && chars[range.lowerBound+left]==next[left] {left+=1}
            while right<count-left && chars[range.upperBound-right-1]==next[next.count-right-1] {right+=1}
            marks+=original.prefix(left)
            marks+=repeatElement(original[range.lowerBound+min(left,range.count-1)],count:next.count-left-right)
            marks+=original.suffix(right)
            end=range.upperBound
        }
        if rich {
            var body=chars,format=styles
            body.replaceSubrange(span,with:content);format.replaceSubrange(span,with:marks)
            let trial=TextBuffer(String(body),styles:format)
            guard trial.chars.count==format.count,RichText.encode(trial).utf8.count<=NativeVolume.limit else {return false}
        }
        if content.elementsEqual(chars[span]) && marks.elementsEqual(styles[span]) {move(span.upperBound);return true}
        select(span)
        record(content,marks)
        return true
    }
    public var activeMarks:UInt8 {
        if selection.isEmpty {return typing ?? (caret>0 ? styles[caret-1]:0)}
        return styles[selection].reduce(15){$0 & $1}
    }
    public func format(_ mask:UInt8) {
        let range=selection,marks=activeMarks
        if range.isEmpty {
            grouping=false
            typing=mask==0 ? 0:marks ^ mask
            return
        }
        let next=styles[range].map{mask==0 ? 0:marks & mask != 0 ? $0 & ~mask:$0 | mask}
        if !styles[range].elementsEqual(next),insert(selected,styles:next) {select(range)}
    }
    @discardableResult public func insert(_ value:String,styles replacement:[UInt8]?=nil)->Bool {
        let size=value.utf8.count
        guard size<=NativeVolume.limit,bytes-selected.utf8.count+size<=NativeVolume.limit,!value.utf8.contains(0) else {return false}
        let content=Array(value)
        let index=selection.isEmpty ? selection.lowerBound-1:selection.lowerBound
        let style=typing ?? (styles.indices.contains(index) ? styles[index]:0)
        let marks=replacement ?? Array(repeating:style,count:content.count)
        guard marks.count==content.count else {return false}
        record(content,marks)
        return true
    }
    private func record(_ content:[Character],_ marks:[UInt8]) {
        let change=Edit(start:selection.lowerBound,removed:Array(chars[selection]),inserted:content,before:Array(styles[selection]),after:marks)
        if change.inserted.isEmpty && change.removed.isEmpty {return}
        let word=change.removed.isEmpty && change.inserted.count==1 && !change.inserted[0].isWhitespace
        if grouping && word && !undoStack.isEmpty {undoStack[undoStack.count-1].inserted+=change.inserted;undoStack[undoStack.count-1].after+=change.after}
        else {
            undoStack.append(change)
            var retained=undoStack.reduce(0){$0+$1.removed.count+$1.inserted.count}
            while undoStack.count>1 && (undoStack.count>128 || retained>2*NativeVolume.limit) {
                let old=undoStack.removeFirst()
                retained-=old.removed.count+old.inserted.count
            }
        }
        redoStack.removeAll()
        apply(change)
        grouping=word
    }
    /// Moves a part to another place, as one step of Undo. It stays chosen.
    public func shift(_ range:Range<Int>,to:Int) {
        guard !range.isEmpty,range.lowerBound>=0,range.upperBound<=chars.count,(0...chars.count).contains(to),to<range.lowerBound || to>range.upperBound else {return}
        let back=to<range.lowerBound,rest=back ? to..<range.lowerBound:range.upperBound..<to
        let order=back ? [range,rest]:[rest,range]
        let next=order.flatMap{Array(chars[$0])},marks=order.flatMap{Array(styles[$0])}
        select(back ? to..<range.upperBound:range.lowerBound..<to)
        guard insert(String(next),styles:marks) else {return}
        let at=back ? to:to-range.count
        select(at..<at+range.count)
    }
    private func word(_ i:Int)->Bool {chars.indices.contains(i) && (chars[i].isLetter || chars[i].isNumber || chars[i]=="_")}
    public func wordEdge(backward:Bool)->Int {
        let step=backward ? -1:1
        var at=caret
        var next:Int {backward ? at-1:at}
        while chars.indices.contains(next) && !word(next) {
            if chars[next].isNewline {return at==caret ? at+step:at}
            at+=step
        }
        while word(next) {at+=step}
        return at
    }
    public func delete(_ backward:Bool=true,to edge:Int?=nil) {
        if selection.isEmpty {move(edge ?? caret+(backward ? -1:1),extend:true)}
        insert("")
    }
    public func undo() {
        guard let last=undoStack.popLast() else {return}
        apply(Edit(start:last.start,removed:last.inserted,inserted:last.removed,before:last.after,after:last.before))
        redoStack.append(last)
    }
    public func redo() {
        guard let last=redoStack.popLast() else {return}
        apply(last);undoStack.append(last)
    }
    /// Nonoverlapping grapheme ranges. The prefix table also bounds work for repetitive input.
    public func hits(_ term:String,caseSensitive:Bool=false,wholeWords:Bool=false)->[Range<Int>] {
        func key(_ c:Character)->String {caseSensitive ? String(c):c.lowercased()}
        let target=term.map(key)
        guard !target.isEmpty,chars.count>=target.count else {return []}
        var prefix=Array(repeating:0,count:target.count)
        func advance(_ length:Int,_ c:String)->Int {
            var j=length
            while j>0 && target[j] != c {j=prefix[j-1]}
            return target[j]==c ? j+1:j
        }
        for i in 1..<target.count {prefix[i]=advance(prefix[i-1],target[i])}
        var results=[Range<Int>](),j=0
        for i in chars.indices {
            j=advance(j,key(chars[i]))
            if j==target.count {
                let start=i+1-j
                if !wholeWords || (!word(start-1) && !word(i+1)) {
                    results.append(start..<(i+1));j=0
                } else {j=prefix[j-1]}
            }
        }
        return results
    }
}
