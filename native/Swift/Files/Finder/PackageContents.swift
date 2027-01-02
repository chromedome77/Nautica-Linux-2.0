import PacificNativeKit

// These keys are display items only. They never enter Finder’s writable file index.
private struct PackageLevel {
    let id:String,stamp:String,sub:String,preview:String?,items:[(String,String)]
}
private var levels=[String:PackageLevel]()
private var order=[String]()
func packageContents(_ place:String)->[(String,String)]? {
    guard let level=levels[place] else {return nil}
    return bundleStamp(level.id)==level.stamp ? level.items:[]
}
func packageMenuItem(_ key:String)->MenuItem? {
    guard key.hasPrefix("app:") else {return nil}
    let id=String(key.dropFirst(4))
    guard let stamp=bundleStamp(id) else {return nil}
    return MenuItem("Show Package Contents",enabled:!applicationBusy) {showPackage(id,stamp,"")}
}
private func showPackage(_ id:String,_ stamp:String,_ sub:String) {
    let origin=page,location=folder
    requestBundleLevel(id,stamp,sub) { path,rows in
        guard page==origin,folder==location,bundleStamp(id)==stamp else {return}
        var root=applicationFolder(id)+"/"+NativeVolume.name(path)
        if let first=levels[root],first.id != id {root+=" ("+id+")"}
        let place=sub.isEmpty ? root:root+"/"+sub
        func discard(_ name:String) {
            if let old=levels.removeValue(forKey:name) {for item in old.items {itemInfo[item.0]=nil}}
        }
        discard(place)
        var items=[(String,String)]()
        for r in rows where r.count==5 && r[0]=="member" && NativeVolume.valid(r[4]) {
            let dir=r[1]=="folder",key=(dir ? "inside:":"member:")+place+"/"+r[4]
            items.append((key,dir ? "folder":"file"))
            let bytes=Int(r[2]) ?? 0
            itemInfo[key]=fileFacts(dir,bytes,Int(r[3]) ?? 0)
        }
        order.removeAll{$0==place}
        order.append(place)
        if order.count>64 {discard(order.removeFirst())}
        let fields=rows.filter{$0.count==3 && $0[0]=="bundleField"}.map{$0[1]+"  "+$0[2]}
        levels[place]=PackageLevel(id:id,stamp:stamp,sub:sub,preview:fields.isEmpty ? nil:fields.joined(separator:"\n"),items:items)
        if folder != place {navigate(place)} else {dirty()}
        if rows.contains(where:{$0.first=="packageLimit"}) {message="Only the first part of this large folder is shown."}
    }
}
func packageMember(_ key:String)->Bool {key.hasPrefix("inside:") || key.hasPrefix("member:")}
func openPackageMember(_ key:String) {
    if canPreview(key) {quickLook(key);return}
    guard key.hasPrefix("inside:") else {inspect(key);return}
    let path=String(key.dropFirst(7))
    guard let level=levels[NativeVolume.parent(path)],level.items.contains(where:{$0.0==key}) else {
        complain("Reopen the package from Applications.");return
    }
    showPackage(level.id,level.stamp,(level.sub.isEmpty ? "":level.sub+"/")+NativeVolume.name(path))
}

func refreshPackage()->Bool {
    guard let level=levels[folder] else {return false}
    showPackage(level.id,level.stamp,level.sub)
    return true
}
func packagePreview(_ key:String)->String? {
    guard key.hasPrefix("member:"),key.hasSuffix("/Contents/Info.plist"),
          let level=levels[NativeVolume.parent(String(key.dropFirst(7)))],level.stamp==bundleStamp(level.id) else {return nil}
    return level.preview
}
