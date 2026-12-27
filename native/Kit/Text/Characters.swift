/// Which visible characters are drawn in colour, and what the keys of a US keyboard type together with Option.
public enum TextCluster {
    /// Digits, # and * stay text. ☺ is text and ☺️ is an emoji, as Unicode's presentation rules say.
    public static func isEmoji(_ c:Character)->Bool {
        let scalars=c.unicodeScalars,first=scalars.first!
        if first.value<0xa9 {return scalars.contains{$0.value==0x20e3}}
        if scalars.contains(where:{$0.value==0xfe0e}) {return false}
        if first.properties.isEmojiPresentation {return true}
        guard first.properties.isEmoji,scalars.count>1 else {return false}
        return scalars.dropFirst().contains{$0.value==0xfe0f || $0.value==0x200d || $0.value==0x20e3 || $0.properties.isEmojiModifier}
    }
}
public struct SpecialCharacter {
    public let section,name,keywords:String,emoji,toned:Bool
    private let codes:[UInt32]
    public static let tones=["Default","Light","Medium-Light","Medium","Medium-Dark","Dark"]
    public init?(_ row:[String]) {
        guard row.count==5,!row[0].isEmpty else {return nil}
        let parts=row[2].split(separator:" ")
        codes=parts.compactMap{$0=="T" ? 0:UInt32($0,radix:16)}
        guard !parts.isEmpty,codes.count==parts.count,codes[0] != 0,codes.allSatisfy({$0==0 || Unicode.Scalar($0) != nil}) else {return nil}
        section=row[0];emoji=row[1]=="e";name=row[3];keywords=row[4];toned=codes.contains(0)
    }
    /// 0 is the default without a tone.
    public func text(tone:Int=0)->String {
        var out="",last:Unicode.Scalar?
        for code in codes {
            if code != 0 {last=Unicode.Scalar(code);out.unicodeScalars.append(last!);continue}
            if (1...5).contains(tone) {out.unicodeScalars.append(Unicode.Scalar(0x1f3fa+UInt32(tone))!)}
            else if last?.properties.isEmojiPresentation==false {out.unicodeScalars.append("\u{fe0f}")}
        }
        if emoji && codes.count==1 && !TextCluster.isEmoji(Character(out)) {out.unicodeScalars.append("\u{fe0f}")}
        return out
    }
    public func matches(_ words:[String])->Bool {
        let all=(name+" "+keywords).lowercased()
        return words.allSatisfy{w in all.hasPrefix(w) || all.contains(" "+w) || all.contains("-"+w)}
    }
    /// Names that begin with the words come first.
    public static func search(_ list:[SpecialCharacter],_ text:String)->[Int] {
        let words=text.lowercased().split(whereSeparator:{$0==" "}).map(String.init)
        guard !words.isEmpty else {return []}
        if let same=list.firstIndex(where:{$0.text()==text}) {return [same]}
        let hits=list.indices.filter{list[$0].matches(words)}
        return hits.filter{list[$0].name.lowercased().hasPrefix(words[0])}+hits.filter{!list[$0].name.lowercased().hasPrefix(words[0])}
    }
}
/// The Option layer of the US layout on a Mac.
public struct OptionKeys {
    private static let plain=pairs("1¡2™3£4¢5∞6§7¶8•9ª0º-–=≠qœw∑r®t†y¥oøpπ[“]‘\\«aåsßd∂fƒg©h˙j∆k˚l¬;…'æzΩx≈cçv√b∫mµ,≤.≥/÷"
        + "!⁄@€#‹$›%ﬁ^ﬂ&‡*°(·)‚_—+±QŒW„E´R‰TˇYÁU¨IˆOØP∏{”}’|»AÅSÍDÎFÏG˝HÓJÔLÒ:Ú\"ÆZ¸X˛CÇV◊BıN˜MÂ<¯>˘?¿")
    private static let marks:[Character:Character]=["`":"`","e":"´","i":"ˆ","n":"˜","u":"¨"]
    private static let joined:[Character:[Character:Character]]=[
        "`":pairs("aàeèiìoòuùAÀEÈIÌOÒUÙ"),"´":pairs("aáeéiíoóuúyýAÁEÉIÍOÓUÚYÝ"),"ˆ":pairs("aâeêiîoôuûAÂEÊIÎOÔUÛ"),
        "˜":pairs("aãnñoõAÃNÑOÕ"),"¨":pairs("aäeëiïoöuüyÿAÄEËIÏOÖUÜYŸ")]
    private static func pairs(_ s:String)->[Character:Character] {
        let c=Array(s)
        return Dictionary(uniqueKeysWithValues:stride(from:0,to:c.count-1,by:2).map{(c[$0],c[$0+1])})
    }
    public private(set) var waiting:Character?
    public init() {}
    /// What a key types. Nil means that the key keeps its own meaning. An empty text waits for the letter under an accent.
    public mutating func typed(_ c:Character,option:Bool)->String? {
        if option {
            if let mark=Self.marks[c] {
                let before=waiting.map(String.init) ?? "";waiting=mark
                return before
            }
            guard let special=Self.plain[c] else {return nil}
            let before=waiting.map(String.init) ?? "";waiting=nil
            return before+String(special)
        }
        guard let mark=waiting else {return nil}
        waiting=nil
        if c==" " {return String(mark)}
        return Self.joined[mark]?[c].map(String.init) ?? String(mark)+String(c)
    }
    public mutating func forget() {waiting=nil}
}
