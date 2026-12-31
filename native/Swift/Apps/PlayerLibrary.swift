import PacificNativeKit
import FoundationEssentials

enum YouTubeMusic {
    static let home="https://music.youtube.com/"
    static func search(_ text:String)->String? {
        let query=text.split(whereSeparator:\.isWhitespace).joined(separator:" ")
        guard !query.isEmpty,query.utf8.count<=512 else {return nil}
        var result=home+"search?q="
        for byte in query.utf8 {
            switch byte {
            case 48...57,65...90,97...122,45,46,95,126:result.unicodeScalars.append(Unicode.Scalar(byte))
            default:result+="%"+String(String(256+Int(byte),radix:16,uppercase:true).suffix(2))
            }
        }
        return result
    }
    static func track(_ text:String)->String? {
        guard text.utf8.count<=2048,!text.contains(where:\.isWhitespace),
              let url=URLComponents(string:text),url.scheme=="https",url.user==nil,url.password==nil,url.port==nil else {return nil}
        let id:String
        switch url.host?.lowercased() {
        case "youtu.be":id=String(url.path.dropFirst())
        case "youtube.com","www.youtube.com","m.youtube.com","music.youtube.com":
            guard url.path=="/watch",let v=url.queryItems?.first(where:{$0.name=="v"})?.value else {return nil}
            id=v
        default:return nil
        }
        guard id.utf8.count==11,id.utf8.allSatisfy({(48...57).contains($0) || (65...90).contains($0) || (97...122).contains($0) || $0==45 || $0==95}) else {return nil}
        return home+"watch?v="+id
    }
}

struct PlayerQueue:Codable {
    var order=[String](),removed=Set<String>(),links=[String:String]()
    func visible(_ available:[String])->[String] {
        let live=Set(available)
        var seen=Set<String>()
        return (order+available).filter { key in
            !removed.contains(key) && seen.insert(key).inserted &&
            (live.contains(key) || (links[key] != nil && YouTubeMusic.track(key)==key))
        }
    }
    // An asynchronously arriving shared folder must not erase positions from the other one.
    mutating func arrange(_ visible:[String]) {
        let shown=Set(visible)
        var next=visible.makeIterator()
        order=order.map{shown.contains($0) ? next.next() ?? $0:$0}
        order+=Array(next)
    }
    mutating func remove(_ key:String) {
        order.removeAll{$0==key}
        if links.removeValue(forKey:key)==nil {removed.insert(key)}
    }
}

struct PlayerSettings:Codable {
    static let themes:[(String,[Int])]=[
        ("Pacific",[0x214369,0x131a30,0x62e5fa,0xad91ff]),
        ("Ember",[0x642343,0x221628,0xffca6e,0xff638a]),
        ("Lagoon",[0x09545e,0x07232b,0x5ff5c4,0x6ac5ff]),
        ("Orchid",[0x492b72,0x19162f,0xe8adff,0xff79bd]),
        ("Slate",[0x343944,0x111319,0xf1f4f8,0x9aa8b7]),
        ("Daylight",[0xf4f8ff,0xcbdff7,0x1165a2,0x6640ab])]
    var palette=themes[0].1,visual=0,rounded=true
    var mix=[0,0,0,0],volume=80,custom:[Int]?,room:String?   // nil is plain stereo
    var valid:Bool {
        [palette,custom ?? palette].allSatisfy{$0.count==4 && $0.allSatisfy{(0...0xffffff).contains($0)}} && (0...3).contains(visual)
        && mix.count==4 && (-100...100).contains(mix[0]) && mix.dropFirst().allSatisfy{(-12...12).contains($0)} && (0...100).contains(volume)
    }
}

final class PlayerLibrary {
    private let domain="org.pacific.player"
    private let store:PacificPreferences?
    private var snapshot=PacificPreferences.Values()
    var queue=PlayerQueue(),settings=PlayerSettings()
    init(_ root:String) {
        store=try? PacificPreferences(root:root)
        guard let values=try? store?.values(domain) else {return}
        snapshot=values
        let decoder=PropertyListDecoder()
        if case .data(let bytes)=values["playlist"],let q=try? decoder.decode(PlayerQueue.self,from:bytes) {queue=q}
        if case .data(let bytes)=values["controls"],let s=try? decoder.decode(PlayerSettings.self,from:bytes),s.valid {settings=s}
    }
    func save(playlist:Bool=false)throws {
        guard let store else {throw PreferenceError.unavailable}
        let key=playlist ? "playlist":"controls",encoder=PropertyListEncoder()
        let data=try playlist ? encoder.encode(queue):encoder.encode(settings)
        try store.update(domain){
            guard $0[key]==snapshot[key] else {throw PreferenceError.conflict}
            $0[key] = .data(data)
        }
        snapshot[key] = .data(data)
    }
}
