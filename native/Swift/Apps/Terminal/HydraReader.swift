import PacificNativeKit

enum HydraReader {
    static let id="hydraActivity"
    private static var logs=[HydraActivity](),selected:HydraActivity?,reader=MarkdownReader()
    static func begin(_ number:Int)->HydraActivity {
        let log=HydraActivity(number)
        logs.insert(log,at:0)
        if logs.count>24 {logs.removeLast()}
        return log
    }
    static func show(_ log:HydraActivity?=nil) {
        if let next=log ?? logs.first,selected !== next {
            selected=next;reader=MarkdownReader();reader.size=14
        }
        if customSize[id]==nil {customSize[id]=Box(0,0,690,510)}
        forgetDesktop(id);openPage(id)
    }
    static func key(_ k:Int32) {
        if k==0xff1b {closePage(id)} else {reader.key(k)}
    }
    static func scroll(_ lines:Int){reader.move(lines*18)}
    private static func save(_ log:HydraActivity) {
        let text=log.markdown
        FinderSheet.present(in:"Documents",name:"Hydra Run \(log.number).md",title:"Save a snapshot",format:"Markdown",ending:".md",accepts:{$0.lowercased().hasSuffix(".md")}) {path,old in
            guard old==nil,!path.hasPrefix("Trash/"),volume.permissions(path)==nil else {return "Choose a new file name."}
            if OtherPlace.has(path) {
                saveOther("other:"+path,old:"",new:text,create:true){if let error=$0 {complain(error)}}
            } else {
                guard volume.save(text,at:path,previous:nil) else {return "Choose a writable folder and a new name."}
                refreshNativeFiles()
            }
            return nil
        }
    }
    static func draw(_ b:Box) {
        let header=DesktopLayout.headerHeight(id)
        if !compactFrames {gpu.text("Hydra Activity",b.cx,b.y+header/2,13,ink,center:true,face:.semibold)}
        let bar=b.child(0,header,b.w,42)
        gpu.paint(bar,colors.pane);gpu.bottomHairline(bar,stroke)
        guard let log=selected else {gpu.text("Start a Hydra job to see its activity.",b.cx,b.cy,14,muted,center:true);return}
        let pick=bar.child(12,8,102,26)
        smallButton(pick,"Run \(log.number)",menu:.down){
            titlePopup(pick,logs.map{entry in MenuItem("Run \(entry.number)",checked:entry===log){show(entry)}})
        }
        smallButton(bar.child(bar.w-106,8,94,26),"Save .md…",primary:true){save(log)}
        if bar.w>=440 {smallButton(bar.child(122,8,86,26),"Windows"){hydraWindows(log,bar.child(122,8,86,26))}}
        if bar.w>=320 {smallButton(bar.child(bar.w-196,8,82,26),"Latest"){reader.move(reader.maximum)}}
        let body=Box(b.x,bar.bottom,b.w,max(1,b.bottom-bar.bottom))
        let follow=reader.offset>=reader.maximum
        reader.draw(body,log.revision,followEnd:follow){log.markdown}
    }
}
