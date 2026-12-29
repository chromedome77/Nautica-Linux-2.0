public enum SourceCode {
    public static let languages=["py":"Python","swift":"Swift","js":"JavaScript","jsx":"JavaScript",
        "ts":"TypeScript","tsx":"TypeScript","json":"JSON","css":"CSS","rs":"Rust","go":"Go",
        "java":"Java","c":"C","h":"C","cpp":"C++","hpp":"C++"]
    public static func language(_ name:String)->String? {
        guard let dot=name.lastIndex(of:".") else {return nil}
        let ext=name[name.index(after:dot)...].lowercased()
        return ["sh","bash","zsh"].contains(ext) ? "Shell":languages[ext]
    }
    public static func detected(_ chars:[Character])->String? {
        for line in chars.prefix(1024).split(whereSeparator:\.isNewline).prefix(12) {
            let text=line.drop(while:\.isWhitespace)
            if text.starts(with:"#!") {return text.starts(with:"#!/usr/bin/python") ? "Python":"Shell"}
            for token in ["def ","from ","async def ","import ","class ","func ","let ","var ","const ","function ","#include ","fn ","public ","struct "] where text.starts(with:token) {
                return token=="def " || token=="async def " ? "Python":"Code"
            }
        }
        return nil
    }
    public static func comment(_ language:String)->String? {
        switch language {
        case "JSON","CSS":return nil
        case "Python","Shell":return "#"
        default:return "//"
        }
    }
}

extension TextBuffer {
    public func lineStarts()->[Int] {
        var lines=[0]
        for i in chars.indices where chars[i].isNewline {lines.append(i+1)}
        return lines
    }
    public func newline(_ language:String)->String {
        var start=selection.lowerBound
        while start>0 && !chars[start-1].isNewline {start-=1}
        let prefix=chars[start..<selection.lowerBound],indent=prefix.prefix{$0==" " || $0=="\t"}
        let last=prefix.last{!$0.isWhitespace}
        let nest=last=="{" || last=="[" || last=="(" || (last==":" && language=="Python")
        let end=start==0 ? chars.first(where:\.isNewline):chars[start-1]
        return String(end ?? "\n")+String(indent)+(nest ? (indent.first=="\t" ? "\t":"    "):"")
    }
    public func toggleComment(_ token:String)->Bool {
        let before=selection
        var lo=before.lowerBound,hi=before.upperBound
        while lo>0 && !chars[lo-1].isNewline {lo-=1}
        if before.isEmpty || !chars[hi-1].isNewline {
            while hi<chars.count && !chars[hi].isNewline {hi+=1}
        }
        let lines=chars[lo..<hi].split(whereSeparator:\.isNewline)
        let starts=lines.compactMap{$0.firstIndex(where:{!$0.isWhitespace})}
        if starts.isEmpty {return true}
        let remove=starts.allSatisfy{chars[$0...].starts(with:token)}
        var out="",at=lo
        for i in starts {
            out+=String(chars[at..<i])
            at=i
            if remove {
                at+=token.count
                if at<hi && chars[at]==" " {at+=1}
            } else {out+=token+" "}
        }
        out+=String(chars[at..<hi])
        select(lo..<hi)
        guard insert(out) else {select(before);return false}
        if before.isEmpty {move(max(lo,before.lowerBound+out.count-(hi-lo)))}
        else {select(lo..<caret)}
        return true
    }
}
