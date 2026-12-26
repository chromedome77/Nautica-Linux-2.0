import PacificNativeKit
import Glibc

private var preference="",choiceList=[(String,String)](),chosen=""
private let controls=[("Position","notification_corner",119),("Size","notification_size",95),("Stay on the screen","notification_seconds",134)]
private func noticeSwitch(_ row:Box,_ label:String,_ key:String){
    let track=row.child(row.w-45,(row.h-16)/2,32,16)
    gpu.text(label,row.x+13,row.cy,13,ink)
    gpu.rect(track,on(key) ? tint:colors.track.rgb,8)
    gpu.rect(track.child(on(key) ? 17:1,1,14,14),0xffffff,7)
    button(row){
        toggle(key)
        if key=="do_not_disturb" && on(key) {dismissBanner()}
    }
}
private func noticeIcon(_ x:Int,_ y:Int,_ size:Int) {
    gpu.rect(Box(x-size/2,y-size/2,size,size),0xff3b30,size/4)
    gpu.icon("pref-notifications",x,y,size*64/100)
}
/// A setting with a button that opens the list of its choices.
func choiceRow(_ title:String,_ key:String,_ w:Int,_ value:String,_ list:[(String,String)])->PrefRow {
    {row in
        let hit=row.child(row.w-w-13,(row.h-24)/2,w,24)
        gpu.text(title,row.x+13,row.cy,13,ink)
        let over=button(hit){preference=key;choiceList=list;chosen=value;popup("notificationChoice",hit.right,hit.cy)}
        card(hit,5,colors.key.rgb,colors.keyline.rgb)
        if over {gpu.rect(hit,ink,5,0.06)}
        gpu.text(list.first{$0.0==value}?.1 ?? "",hit.x+12,hit.cy,13,ink)
        symbol("down",hit.right-15,hit.cy,13,ink)
    }
}
func notificationPane(_ area:Box) {
    settingsScroll(area,820){b in
        let layout=NotificationLayout(b),head=layout.header,group=layout.group
        card(head,7,tile,colors.s_line.rgb)
        noticeIcon(head.cx,head.y+37,52)
        gpu.text("Notifications",head.cx,head.y+82,19,ink,true,center:true)
        gpu.text("Where notifications appear, and when apps may interrupt you.",head.cx,head.y+109,13,muted,center:true)
        card(group,7,tile,colors.s_line.rgb)
        let screen=layout.screen
        gpu.thumbnail(gpu.wallpaperID,screen,10)
        gpu.clipped(screen.child(0,0,screen.w,9)){gpu.rect(screen,0xffffff,10,0.55)}
        gpu.rect(screen.child(78,136,92,15),0xffffff,5,0.5)
        for (i,choice) in (NotificationLayout.choices["notification_corner"] ?? []).enumerated() {
            let key=choice.0
            let r=layout.sample(key,size:prefs["notification_size"] ?? "regular")
            let over=button(screen.child(i%2*124,i/2*77,124,78)){prefs["notification_corner"]=key}
            if key==prefs["notification_corner"] {
                gpu.rect(r.inset(-1).offset(0,1),0,7,0.25)
                gpu.rect(r,0xffffff,6,0.97)
                let h=r.h,show=on("notification_text")
                gpu.rect(r.child(h/4,h/4,h/2,h/2),tint,3)
                gpu.rect(r.child(23*h/24,(show ? 7:10)*h/24,26*h/24,4),0x1a1a1e,2,0.85)
                if show {gpu.rect(r.child(23*h/24,14*h/24,38*h/24,4),0x1a1a1e,2,0.4)}
            } else {
                gpu.rect(r,0xffffff,6,over ? 0.42:0.2);gpu.outline(r,6,0xffffff,0.75)
            }
        }
        for i in 0..<5 {
            let row=layout.row(i)
            gpu.rect(row.child(13,0,row.w-26,1),colors.s_line.rgb)
            if i<3 {
                let (title,key,w)=controls[i]
                let label=NotificationLayout.choices[key]?.first(where:{$0.0==prefs[key]})?.1 ?? "Automatic"
                let hit=row.child(row.w-w-13,11,w,24)
                gpu.text(title,row.x+13,row.cy,13,ink)
                let over=button(hit){preference=key;choiceList=NotificationLayout.choices[key] ?? [];chosen=prefs[key] ?? "";popup("notificationChoice",hit.right,hit.cy)}
                card(hit,5,colors.key.rgb,colors.keyline.rgb)
                if over {gpu.rect(hit,ink,5,0.06)}
                gpu.text(label,hit.x+12,hit.cy,13,ink)
                symbol("down",hit.right-15,hit.cy,13,ink)
            } else if i==3 {noticeSwitch(row,"Show the message text","notification_text")}
            else {noticeSwitch(row,"Show buttons","notification_buttons")}
        }
        gpu.text("Right-click a notification for its settings, and for its buttons when they are turned off here.",b.x+6,b.y+569,12,muted)
        let calendar=b.child(0,590,b.w,46),quiet=b.child(0,671,b.w,46),center=b.child(0,752,b.w,48)
        for row in [calendar,quiet,center] {card(row,7,tile,colors.s_line.rgb)}
        noticeSwitch(calendar,"Show notifications with the calendar","date_notifications")
        gpu.text("When you click the date in the menu bar. You can always right-click the date to see them.",b.x+6,b.y+650,12,muted)
        noticeSwitch(quiet,"Do Not Disturb","do_not_disturb")
        gpu.text("Notifications still collect in Notification Center, but nothing pops up.",b.x+6,b.y+731,12,muted)
        gpu.text("Notification Center",center.x+13,center.cy,13,ink)
        smallButton(center.child(center.w-73,10,60,28),"Open"){noticeOffset=0;overlay="notifications"}
    }
}
func notificationChoices() {
    let list=choiceList
    let h=list.count*28+10
    let b=Box(menuX-171,max(34,min(height-h-8,menuY-18)),171,h)
    shadow(b);card(b,9,panel,stroke)
    for (i,pair) in list.enumerated(){
        let row=b.child(4,5+i*28,b.w-8,28)
        let over=button(row){prefs[preference]=pair.0;overlay=""}
        if over {gpu.rect(row,tint,5)}
        if pair.0==chosen {symbol("check",row.x+12,row.cy,14,over ? 0xffffff:ink)}
        gpu.text(pair.1,row.x+25,row.cy,13,over ? 0xffffff:ink)
    }
}

private struct Notice {
    let title,body,route,time:String
}
var dateArea=Box(0,0,0,0),noticeOffset=0
private var historyNotes=[Notice](),noticeLimit=0
private var banner:Notice?,expires=0.0,bannerArea=Box(0,0,0,0)
private var contextNote:Notice?,noticeAreas=[(Box,Notice)]()
private func dismissBanner(){banner=nil;expires=0;notify_wakeup(0)}
/// Takes a notice away whose question is answered.
func withdrawNotice(_ title:String,_ text:String) {if banner?.title==title && banner?.body==text {dismissBanner();dirty()}}
/// A notice that `waits` stays until somebody clicks it or closes it.
func postNotice(_ title:String,_ text:String,_ route:String,quiet:Bool=false,waits:Bool=false){
    let n=Notice(title:title,body:text,route:route,time:String(cString:clock_text("%H:%M")))
    historyNotes.insert(n,at:0)
    if historyNotes.count>50 {historyNotes.removeLast()}
    if on("do_not_disturb") {dismissBanner();return}
    if !quiet {hear(.notice)}
    banner=n
    let seconds=Int(prefs["notification_seconds"] ?? "") ?? 0
    expires=seconds<0 || waits ? 0:frame_time()+Double(seconds==0 ? 5:seconds)
    notify_wakeup(expires);dirty()
}
private func openNotice(_ n:Notice) {
    dismissBanner()
    if n.route.hasPrefix("build:") {draftViewer(String(n.route.dropFirst(6)))}
    else if n.route.hasPrefix("ask:") {askAI(String(n.route.dropFirst(4)))}
    else if n.route.hasPrefix("settings:") {settingsPage(String(n.route.dropFirst(9)))}
    else {openPage(n.route)}
}
private func noticeRow(_ b:Box,_ n:Notice,compact:Bool){
    let show=on("notification_text")
    let right=compact && on("notification_buttons") ? 111:69
    noticeIcon(b.x+26,b.cy,30)
    gpu.text(gpu.fitted(n.title,b.w-right-47,13,face:.semibold),b.x+49,b.cy-(show ? 10:0),13,ink,true)
    if show {gpu.text(gpu.fitted(n.body,b.w-70,12),b.x+49,b.cy+11,12,muted)}
    button(b){openNotice(n)}
    if compact && on("notification_buttons"){
        gpu.text(n.route.hasPrefix("ask:") ? "Ask":"Open",b.right-79,b.cy-10,12,tint)
        symbol("close",b.right-17,b.cy-10,14)
        button(b.child(b.w-32,0,32,33)){dismissBanner()}
    } else {trailing(n.time,b.right-14,b.cy-(show ? 10:0),54,11)}
}
func notificationBanner(){
    guard let n=banner else {return}
    if on("do_not_disturb") || (expires>0 && expires<=frame_time()) {dismissBanner();return}
    let b=NotificationLayout.banner(DesktopLayout.workArea(full,dock:dockSize,hidden:autoHide),corner:prefs["notification_corner"] ?? "",size:prefs["notification_size"] ?? "")
    bannerArea=b;shadow(b,16);gpu.frost(b,16);gpu.rect(b,panel,16,0.92);rim(b,16)
    noticeRow(b,n,compact:true)
}
func scrollNotices(_ by:Int){noticeOffset=max(0,min(noticeLimit,noticeOffset+by));dirty()}
func notificationCenter(calendar:Bool=false){
    dismissBanner()
    let y=Metric.barHeight+Metric.widgetEdge+(calendar ? Metric.widgetSize+Metric.widgetGap:0)
    let w=Metric.widgetSize*2+Metric.widgetGap
    let count=min(6,max(1,(height-y-98)/64))
    let b=Box(width-Metric.widgetEdge-w,y,w,92+max(1,min(count,historyNotes.count))*64)
    shadow(b,18);gpu.frost(b,18);gpu.rect(b,panel,18,0.94);rim(b,18);button(b){}
    gpu.text("Notification Center",b.x+16,b.y+25,16,ink,true)
    if !historyNotes.isEmpty {
        gpu.text("Clear All",b.right-72,b.y+25,12,tint)
        button(b.child(w-85,7,78,32)){historyNotes=[];noticeOffset=0}
    } else {gpu.text("No new notifications",b.cx,b.y+75,13,muted,center:true)}
    noticeAreas=[]
    noticeLimit=max(0,historyNotes.count-count)
    noticeOffset=min(noticeLimit,noticeOffset)
    for (i,n) in historyNotes.dropFirst(noticeOffset).prefix(count).enumerated() {
        let row=b.child(8,44+i*64,w-16,61)
        gpu.rect(row,ink,10,0.05);noticeRow(row,n,compact:false);noticeAreas.append((row,n))
    }
    smallButton(b.child(13,b.h-38,106,25),"Send Test"){
        overlay="";postNotice("Notifications","Your notification settings are ready.","settings:notifications")
    }
    smallButton(b.child(b.w-107,b.h-38,94,25),"Settings…"){settingsPage("notifications")}
}
func noticeContext(_ x:Int,_ y:Int)->Bool {
    if dateArea.has(x,y) {noticeOffset=0;popup("notifications");return true}
    if overlay.isEmpty && bannerArea.has(x,y) {contextNote=banner}
    else if overlay=="notifications" || (overlay=="date" && on("date_notifications")) {contextNote=noticeAreas.first(where:{$0.0.has(x,y)})?.1}
    else {return false}
    if contextNote==nil {return false}
    popup("notificationMenu",x,y);return true
}
func notificationMenu(){
    let b=Box(min(width-213,menuX),max(33,min(height-105,menuY)),205,94)
    shadow(b);card(b,9,panel,stroke)
    for (i,title) in ["Open","Dismiss","Notification Settings…"].enumerated(){
        let r=b.child(5,5+28*i,b.w-10,28)
        let over=button(r){
            overlay=""
            if i==0,let n=contextNote {openNotice(n)}
            else if i==2 {settingsPage("notifications")}
            else {dismissBanner()}
            contextNote=nil
        }
        if over {gpu.rect(r,tint,5)}
        gpu.text(title,r.x+10,r.cy,13,over ? 0xffffff:ink)
    }
}
