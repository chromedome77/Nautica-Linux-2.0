import PacificNativeKit

struct MusicResult {
    let id,title,uploader,duration,views,published:String
    var url:String {YouTubeMusic.home+"watch?v="+id}
    init?(_ row:[String]) {
        guard row.count==6,!row[1].isEmpty,YouTubeMusic.track(YouTubeMusic.home+"watch?v="+row[0])==YouTubeMusic.home+"watch?v="+row[0] else {return nil}
        id=row[0];title=row[1];uploader=row[2];duration=row[3];views=row[4];published=row[5]
    }
}

final class PlayerSearch {
    private var serial=0,selected=0
    private var rows=[MusicResult](),message="",audio="",video="",image=""
    private var areas=[(Box,MusicResult)]()
    private var current:MusicResult? {rows.indices.contains(selected) ? rows[selected]:nil}
    private func send(_ verb:String,_ text:String="") {
        serial+=1
        if !sendRecord("music",String(serial)+"\t"+verb+"\t"+text) {message="Search is unavailable. Try again."}
    }
    func clear() {
        rows=[];areas=[];message="";image=""
        send("clear")
    }
    func submit(_ query:String) {
        rows=[];areas=[];selected=0;message="Searching YouTube…"
        send("search",query)
    }
    func receive() {
        let reply=readRows("/run/music/status")
        guard let head=reply.first,head.count>=2,Int(head[0])==serial else {return}
        switch head[1] {
        case "list":
            rows=reply.dropFirst().compactMap(MusicResult.init)
            if rows.isEmpty {message="No matches. Try another title or artist."}
            else {select(0)}
        case "detail" where head.count==6 && head[2]==current?.id:
            audio=head[3];video=head[4];image=head[5]==head[2] ? "/run/music/"+head[2]+".jpg":""
            message=""
        default:message=rows.isEmpty ? "Couldn’t reach YouTube. Check your connection and try again.":"Preview unavailable"
        }
    }
    private func select(_ index:Int) {
        guard rows.indices.contains(index) else {return}
        selected=index;audio="";video="";image="";message="Loading preview…"
        send("preview",rows[index].id)
    }
    func step(_ delta:Int) {
        guard !rows.isEmpty else {return}
        select((selected+rows.count+delta)%rows.count)
    }
    func result(_ x:Int,_ y:Int)->MusicResult? {areas.first{$0.0.has(x,y)}?.1}
    func draw(_ b:Box,saved:[String:String],add:@escaping (MusicResult)->Void) {
        areas.removeAll(keepingCapacity:true)
        guard b.h>=32 else {return}
        guard let item=current else {gpu.text(message,b.cx,b.cy,13,muted,center:true,limit:b.w-20);return}
        let width=min(345,b.w*44/100),detail=b.child(width+12,0,b.w-width-24,b.h)
        let count=max(1,min(3,(b.h-26)/40))
        let start=max(0,min(rows.count-count,selected-count/2))
        let blue=colors.accent("blue")
        gpu.rect(b.child(width,2,1,b.h-11),ink,0,0.1)
        for i in rows.indices.dropFirst(start).prefix(count) {
            let row=b.child(7,(i-start)*40,width-14,38),r=rows[i]
            if row.bottom>b.bottom {break}
            areas.append((row,r))
            let over=windowTool(row,"music."+r.id,r.title,checked:i==selected){self.select(i)}
            if i==selected || over {gpu.rect(row,i==selected ? blue:ink,7,i==selected ? 0.15:0.06)}
            let seconds=gpu.measure(r.duration,11)
            gpu.text(r.title,row.x+9,row.y+11,12,ink,limit:row.w-18,face:.semibold)
            gpu.text(r.uploader,row.x+9,row.y+27,11,muted,limit:row.w-24-seconds)
            gpu.text(r.duration,row.right-seconds-9,row.y+27,11,muted)
        }
        if b.h>=count*40+24 {
            let y=b.y+count*40+11
            gpu.text(String(selected+1)+" of "+String(rows.count),b.x+width/2,y,11,muted,center:true)
            for delta in [-1,1] {
                let box=Box(b.x+width/2+delta*62-16,y-11,32,22)
                if windowTool(box,delta<0 ? "music.prev":"music.next",delta<0 ? "Previous result":"Next result",enabled:rows.count>1,{self.step(delta)}) {gpu.rect(box,ink,6,0.09)}
                gpu.text(delta<0 ? "‹":"›",box.cx,box.cy-1,18,ink,center:true)
            }
        }
        areas.append((detail,item))
        let preview=detail.child(0,1,96,54)
        gpu.rect(preview,ink,6,0.075)
        if !image.isEmpty,let size=gpu.photoSize(image),size.0>0 {gpu.photo(image,preview,6,1)}
        else {symbol("music",preview.cx,preview.cy,20,muted)}
        let x=preview.right+10,w=detail.right-x
        gpu.text(item.title,x,b.y+9,13,ink,limit:w,face:.semibold)
        gpu.text(item.uploader,x,b.y+28,12,ink,limit:w)
        let info=[item.views.isEmpty ? "":item.views+" views",item.published].filter{!$0.isEmpty}.joined(separator:" · ")
        gpu.text(info,x,b.y+46,11,muted,limit:w)
        if !message.isEmpty {gpu.text(message,detail.x,b.y+77,12,muted,limit:detail.w)}
        else {
            for (i,spec) in [audio,video].enumerated() {
                let y=b.y+72+i*18
                gpu.text(i==0 ? "Audio":"Video",detail.x,y,11,muted)
                gpu.text(spec.isEmpty ? "Quality unavailable":spec,detail.x+48,y,12,ink,limit:detail.w-48)
            }
        }
        guard b.h>=138 else {return}
        let exists=saved[item.url] != nil
        let copy=detail.child(0,107,92,27),save=detail.child(detail.w-133,107,133,27)
        let hover=windowTool(copy,"music.copy","Copy link"){pasteboard=item.url}
        gpu.rect(copy,ink,7,hover ? 0.12:0.06)
        gpu.text("Copy Link",copy.cx,copy.cy,12,ink,center:true)
        let label=exists ? "In Playlist":"Add to Playlist"
        let over=windowTool(save,"music.add",label,enabled:!exists){add(item)}
        gpu.rect(save,blue,7,exists ? 0.1:over ? 0.85:1)
        gpu.text(label,save.cx,save.cy,12,exists ? ink:0xffffff,center:true,face:.semibold)
    }
}
