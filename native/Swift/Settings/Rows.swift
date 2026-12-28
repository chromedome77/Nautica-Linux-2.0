// The rows that settings pages are made of.
import PacificNativeKit
import FoundationEssentials
import Glibc

typealias PrefRow=(Box)->Void
typealias PrefSection=(String,[PrefRow])
func paneLink(_ id:String,_ detail:String="")->PrefRow {
    {r in
        guard let item=panes.first(where:{$0.first==id && $0.count>=3}) else {return}
        gpu.rect(Box(r.x+13,r.cy-12,24,24),Int(item[2],radix:16) ?? tint,6)
        gpu.icon(id=="about" ? "pk-ring-info":"pref-"+id,r.x+25,r.cy,16)
        settingValue(r,item[1],detail,leading:46,link:id){settingsPage(id)}
    }
}
func readout(_ title:String,_ value:String,_ action:(()->Void)?=nil)->PrefRow {
    {r in settingValue(r,title,value,action)}
}
func prefAction(_ title:String,_ label:String,enabled:Bool=true,primary:Bool=false,_ perform:@escaping ()->Void)->PrefRow {
    {r in
        let w=gpu.measure(label,13,face:.medium)+25
        gpu.text(gpu.fitted(title,r.w-w-44,13),r.x+13,r.cy,13,ink)
        smallButton(r.child(r.w-w-13,(r.h-26)/2,w,26),label,enabled:enabled,primary:primary,id:ControlID(windowScope(drawing),"action."+String(title.hashValue)+"."+label),perform)
    }
}
func prefSwitch(_ title:String,_ enabled:Bool,key:String?=nil,default value:Bool?=nil,_ change:@escaping ()->Void)->PrefRow {
    let draw:PrefRow={r in
        let control=key.map{(ControlID(ControlScope(drawing,pane),$0),title)}
        option(r,gpu.fitted(title,r.w-80,13),enabled,control:control,change)
    }
    guard let value else {return draw}
    return resettable(draw,enabled != value,change)
}
func prefToggle(_ title:String,_ key:String)->PrefRow {
    prefSwitch(title,on(key),key:key,default:nativePrefs.inherited[key]=="1"){
        toggle(key)
        if ["leftHanded","naturalScroll"].contains(key) {configureInput()}
        if key=="clock_seconds" {second_clock(on(key) ? 1:0)}
    }
}
func prefScale(_ title:String,_ value:Int,_ low:Int,_ high:Int,_ unit:String,gradient:Int?=nil,reserve:Bool=false,apply:(()->Void)?=nil,_ set:@escaping (Int)->Void)->PrefRow {
    {r in
        let w=min(220,r.w-254-(reserve ? 74:0))
        let track=Box(r.right-w-(reserve ? 94:23),r.cy-13,w,26)
        let label=String(value)+unit
        gpu.text(gpu.fitted(title,track.x-r.x-gpu.measure(label,13)-44,13),r.x+13,r.cy,13,ink)
        trailing(label,track.x-21,r.cy,85)
        let mark=(value-low)*w/(high-low)
        if let gradient {
            let bar=track.child(0,8,w,10)
            gpu.gradient(bar,5,Color(0),Color(gradient),Color(0xffffff))
            gpu.outline(bar,5,ink,0.19)
        } else {
            gpu.rect(track.child(0,11,w,4),colors.track.rgb,2)
            gpu.rect(track.child(0,11,mark,4),tint,2)
        }
        let knob=track.child(mark-8,5,16,16)
        gpu.rect(knob.offset(0,1).inset(-1),0,9,0.17)
        gpu.rect(knob,0xffffff,8)
        slider(track){pos in set(low+((high-low)*pos+w/2)/w)}
        if let apply=apply {smallButton(r.child(r.w-74,9,61,26),"Apply",primary:true,apply)}
    }
}
func spacingRow(_ title:String,_ key:String,_ value:Int,_ original:Int,_ range:ClosedRange<Int>)->PrefRow {
    resettable(prefScale(title,value,range.lowerBound,range.upperBound," pt"){
        prefs[key]=$0==original ? nil:String($0)
    },value != original){prefs[key]=nil}
}
func scalar(_ title:String,_ key:String,_ def:Int,_ low:Int,_ high:Int,_ unit:String)->PrefRow {
    let initial=nativePrefs.inherited[key]
    func set(_ value:String?) {
        prefs[key]=value
        if key=="keyDelay" || key=="keyRate" {configureInput()}
    }
    return resettable(prefScale(title,number(key,def),low,high,unit){set(String($0))},
                      prefs[key] != initial){set(initial)}
}
func segmented(_ title:String,_ choices:[String],_ index:Int,default value:Int?=nil,_ change:@escaping (Int)->Void)->PrefRow {
    let draw:PrefRow={r in
        let w=min(91,(r.w-gpu.measure(title,13)-47)/choices.count)
        let b=Box(r.right-14-w*choices.count,r.cy-13,w*choices.count,26)
        gpu.text(title,r.x+13,r.cy,13,ink)
        gpu.paint(b,colors.fill,6)
        for (i,label) in choices.enumerated(){
            let cell=b.child(i*w,0,w,26)
            if i==index {card(cell,6,colors.key.rgb,colors.keyline.rgb)}
            let over=windowTool(cell,"segment."+title+"."+label,title+" "+label,checked:i==index){change(i)}
            if over && i != index {gpu.rect(cell.inset(1),ink,5,0.055)}
            gpu.text(gpu.fitted(label,w-4,12),cell.cx,cell.cy,12,ink,center:true)
        }
    }
    guard let value,choices.indices.contains(value) else {return draw}
    return resettable(draw,index != value){change(value)}
}
func settingsScroll(_ b:Box,_ height:Int,_ draw:(Box)->Void) {
    let extra=max(0,height-b.h),offset=min(extra,scroll*24)
    maxScroll=(extra+23)/24
    gpu.clipped(b){draw(b.offset(0,-offset))}
    scrollIndicator(b,offset,extra){scroll=($0+23)/24}
}
extension SettingsGroup {
    func draw(){
        guard count>0 else {return}
        card(box,10,tile,colors.s_line.rgb)
        let first=max(1,(gpu.clip.y-box.y)/pitch),end=min(count,(gpu.clip.bottom-box.y)/pitch+1)
        if first<end {for i in first..<end {gpu.rect(separator(i),colors.s_line.rgb)}}
    }
}
func settingValue(_ r:Box,_ key:String,_ value:String,leading:Int=13,link:String?=nil,_ route:(()->Void)?=nil) {
    if let route=route {
        let over:Bool
        if let link,drawing=="settings" {
            over=controlButton(r,ControlID(ControlScope(drawing,pane),"pane."+link),.button,key,route)
        } else {over=button(r,route)}
        if over {gpu.rect(r.inset(2),ink,6,0.045)}
        symbol("forward",r.right-18,r.cy,15)
    }
    let edge=r.right-(route==nil ? 13:36),room=edge-r.x-leading
    let title=gpu.fitted(key,value.isEmpty ? room:room*2/3,13)
    gpu.text(title,r.x+leading,r.cy,13,ink)
    if !value.isEmpty {trailing(value,edge,r.cy,room-gpu.measure(title,13)-14)}
}
