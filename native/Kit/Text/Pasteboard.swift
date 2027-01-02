/// Identifiers match the Pacific AppKit bridge. Use a reverse-DNS identifier for a private format.
public struct PasteboardType: RawRepresentable, Hashable, Sendable {
    public let rawValue:String
    public init(rawValue:String) {self.rawValue=rawValue}
    public init(_ id:String) {rawValue=id}
    public static let string=Self("public.utf8-plain-text"),html=Self("public.html"),rtf=Self("public.rtf"),
                      wav=Self("com.microsoft.waveform-audio"),ogg=Self("org.xiph.ogg-audio"),mp3=Self("public.mp3"),
                      flac=Self("org.xiph.flac"),audioClip=Self("org.pacific.audio-clip"),png=Self("public.png"),jpeg=Self("public.jpeg"),pdf=Self("com.adobe.pdf"),
                      svg=Self("public.svg-image"),filePath=Self("org.pacific.paths"),marks=Self("org.pacific.marks")
}

/// One logical item, in producer order. Copies share the result of a promise, never subsequent edits.
public struct PasteboardItem {
    public typealias Reply=([UInt8]?)->Void
    private final class Value {
        var bytes:[UInt8]?,make:(()->[UInt8]?)?,fetch:((@escaping Reply)->Void)?
        var waiting=[Reply]()
        init(bytes:[UInt8]?=nil,make:(()->[UInt8]?)?=nil,fetch:((@escaping Reply)->Void)?=nil) {
            self.bytes=bytes;self.make=make;self.fetch=fetch
        }
        func read()->[UInt8]? {
            if let provider=make {make=nil;bytes=provider()}
            return bytes
        }
        func load(_ reply:@escaping Reply) {
            if !waiting.isEmpty {waiting.append(reply);return}
            guard let start=fetch else {reply(read());return}
            waiting=[reply];fetch=nil
            start { data in
                self.bytes=data
                let replies=self.waiting
                self.waiting=[]
                for send in replies {send(data)}
            }
        }
    }
    private var values=[PasteboardType:Value]()
    public private(set) var types=[PasteboardType]()
    public init() {}
    public init(text:String,styles:[UInt8]=[]) {
        setString(text)
        if styles.contains(where:{$0 != 0}),styles.count==text.count {
            setDataProvider(forType:.marks){Array(TextMarks.runs(text,styles).utf8)}
            setDataProvider(forType:.html) {
                let body=RichText.encode(TextBuffer(text,styles:styles))
                return Array(("<meta charset=\"utf-8\"><span style=\"white-space:pre-wrap\">"+body+"</span>").utf8)
            }
        }
    }
    public init(filePath:String) {
        setString(filePath,forType:.filePath)
        setString(NativeVolume.name(filePath))
    }
    private mutating func set(_ type:PasteboardType,_ value:Value) {
        if values.updateValue(value,forKey:type)==nil {types.append(type)}
    }
    public mutating func setData(_ bytes:[UInt8],forType type:PasteboardType) {set(type,Value(bytes:bytes))}
    public mutating func setString(_ text:String,forType type:PasteboardType = .string) {setData(Array(text.utf8),forType:type)}
    public mutating func setDataProvider(forType type:PasteboardType,_ provider:@escaping ()->[UInt8]?) {set(type,Value(make:provider))}
    public mutating func setDeferredRead(forType type:PasteboardType,_ start:@escaping (@escaping Reply)->Void) {set(type,Value(fetch:start))}
    public func availableType(from preferred:[PasteboardType])->PasteboardType? {preferred.first{values[$0] != nil}}
    /// A bridge can advertise a promise without resolving it.
    public func depositedData(forType type:PasteboardType)->[UInt8]? {values[type]?.bytes}
    public func data(forType type:PasteboardType)->[UInt8]? {values[type]?.read()}
    public func string(forType type:PasteboardType = .string)->String? {data(forType:type).map{String(decoding:$0,as:UTF8.self)}}
    /// Also works with representations supplied by another process. Completion runs on the desktop thread.
    public func loadData(forType type:PasteboardType,completion:@escaping Reply) {
        guard let value=values[type] else {completion(nil);return}
        value.load(completion)
    }
}

/// Native views run on one desktop thread. Only general is bridged to the seat by the desktop.
/// A separate instance is useful for a drag or a private transfer.
public final class Pasteboard {
    public static let general=Pasteboard()
    public private(set) var changeCount=0
    public private(set) var items=[PasteboardItem]()
    public private(set) var types=[PasteboardType]()
    public init() {}
    @discardableResult public func writeObjects(_ next:[PasteboardItem])->Int {
        var seen=Set<PasteboardType>()
        items=next
        types=next.flatMap{$0.types}.filter{seen.insert($0).inserted}
        changeCount+=1
        return changeCount
    }
    @discardableResult public func clearContents()->Int {writeObjects([])}
    @discardableResult public func setString(_ text:String,forType type:PasteboardType = .string)->Int {
        var item=PasteboardItem()
        item.setString(text,forType:type)
        return writeObjects([item])
    }
    public func availableType(from preferred:[PasteboardType])->PasteboardType? {preferred.first{types.contains($0)}}
    public func data(forType type:PasteboardType)->[UInt8]? {
        let revision=changeCount
        let data=items.first{$0.types.contains(type)}?.data(forType:type)
        return revision==changeCount ? data:nil
    }
    public func string(forType type:PasteboardType = .string)->String? {
        let revision=changeCount,strings=items.compactMap{$0.string(forType:type)}
        return revision==changeCount && !strings.isEmpty ? strings.joined(separator:"\n"):nil
    }
    public func loadStyles(for text:String,completion:@escaping ([UInt8]?)->Void) {
        loadData(forType:.marks){bytes in
            let styles=TextMarks.styles(text,String(decoding:bytes ?? [],as:UTF8.self))
            completion(styles.count==text.count ? styles:nil)
        }
    }
    public func loadData(forType type:PasteboardType,completion:@escaping PasteboardItem.Reply) {
        guard let item=items.first(where:{$0.types.contains(type)}) else {completion(nil);return}
        let revision=changeCount
        item.loadData(forType:type){data in completion(self.changeCount==revision ? data:nil)}
    }
}
