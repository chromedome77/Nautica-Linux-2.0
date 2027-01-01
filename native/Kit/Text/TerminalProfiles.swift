import FoundationEssentials

public struct TerminalTheme:Equatable,Codable,Sendable {
    public var paper,ink,accent:Int
    public init(_ paper:Int,_ ink:Int,_ accent:Int) {self.paper=paper;self.ink=ink;self.accent=accent}
    public static let presets:[(String,Self?)]=[
        ("System",nil),
        ("Graphite",Self(0x17181d,0xe5e6eb,0xb5bbff)),
        ("Ocean",Self(0x0a1b31,0xd9ecff,0x61caff)),
        ("Forest",Self(0x10241f,0xe0f6e9,0x71e0ac)),
        ("Plum",Self(0x27182f,0xffe8f8,0xf89bda)),
        ("Paper",Self(0xfbf5e9,0x312b27,0x895220))
    ]
    public var light:Bool {MenuColors.luminance(paper)>0.179}
    public var legible:Bool {
        let base=MenuColors.luminance(paper)+0.05
        func contrast(_ color:Int)->Double {
            let text=MenuColors.luminance(color)+0.05
            return max(base,text)/min(base,text)
        }
        return contrast(ink)>=4.5 && contrast(accent)>=3
    }
}

public struct TerminalProfile:Equatable,Codable {
    public enum Shell:String,CaseIterable,Codable {
        case bash,sh,zsh,fish,dash
        public var title:String {
            switch self {case .bash:return "Bash";case .sh:return "POSIX sh";case .zsh:return "Zsh";case .fish:return "Fish";case .dash:return "Dash"}
        }
    }
    public let id:UUID
    public var name:String,shell:Shell,folder:String,theme:TerminalTheme?
    public init(_ name:String) {self.name=name;id=UUID();shell = .bash;folder="~"}
    public var issue:String? {
        if name.allSatisfy(\.isWhitespace) || name.count>32 || name.contains(where:{$0.isNewline || $0=="\t"}) {return "Use a profile name of 1–32 characters."}
        if folder.utf8.count>2048 || folder.unicodeScalars.contains(where:{$0.value<32 || $0.value==127}) ||
            !(folder.isEmpty || folder=="~" || folder.hasPrefix("~/") || folder.hasPrefix("/")) || folder.split(separator:"/").contains("..") {
            return "Use a path in your home, such as ~/Projects."
        }
        if let theme {
            guard [theme.paper,theme.ink,theme.accent].allSatisfy({(0...0xffffff).contains($0)}),theme.legible else {return "Increase the contrast with the background."}
        }
        return nil
    }
}

public struct TerminalProfiles:Codable,Equatable {
    public var list:[TerminalProfile]
    public var preferred:UUID
    public var standard:TerminalProfile {list.first{$0.id==preferred} ?? list[0]}
    public init(_ saved:String?=nil) {
        if let saved,saved.utf8.count<=65536,let profiles=try? JSONDecoder().decode(Self.self,from:Data(saved.utf8)),profiles.issue==nil {
            self=profiles
        } else {
            let first=TerminalProfile("Default")
            list=[first];preferred=first.id
        }
    }
    public var issue:String? {
        guard (1...8).contains(list.count),Set(list.map(\.id)).count==list.count,list.contains(where:{$0.id==preferred}) else {return "Choose a default profile."}
        if let problem=list.compactMap(\.issue).first {return problem}
        return Set(list.map{$0.name.lowercased()}).count==list.count ? nil:"Choose a different name for each profile."
    }
    public var saved:String? {
        let encoder=JSONEncoder()
        encoder.outputFormatting=[.sortedKeys,.withoutEscapingSlashes]
        guard issue==nil,let bytes=try? encoder.encode(self) else {return nil}
        return String(decoding:bytes,as:UTF8.self)
    }
}
