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
        let range=selection, next=Array(value), count=range.count
        guard !range.isEmpty else {return insert(value)}
        var left=0,right=0
        while left<min(count,next.count) && chars[range.lowerBound+left]==next[left] {left+=1}
        while right<min(count,next.count)-left && chars[range.upperBound-right-1]==next[next.count-right-1] {right+=1}
        let inherited=styles[range.lowerBound+min(left,count-1)]
        let original=styles[range]
        let middle=Array(repeating:inherited,count:next.count-left-right)
        return insert(value,styles:Array(original.prefix(left))+middle+Array(original.suffix(right)))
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
        let change=Edit(start:selection.lowerBound,removed:Array(chars[selection]),inserted:content,before:Array(styles[selection]),after:marks)
        if change.inserted.isEmpty && change.removed.isEmpty {return true}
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
        return true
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
    public func delete(_ backward:Bool=true) {
        if selection.isEmpty {move(caret+(backward ? -1:1),extend:true)}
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
    public func hits(_ term:String)->[Range<Int>] {
        let target=term.map{$0.lowercased()}
        guard target.count>0,chars.count>=target.count else {return []}
        var results=[Range<Int>](),i=0
        while i<=chars.count-target.count {
            if target.indices.allSatisfy({chars[i+$0].lowercased()==target[$0]}) {
                results.append(i..<(i+target.count))
                i+=target.count
            } else {i+=1}
        }
        return results
    }
}
