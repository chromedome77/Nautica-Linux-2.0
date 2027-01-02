import Glibc
import PacificNativeKit

private let agendaDomain="org.pacific.reminders"
private var agendaDB:PacificPreferences?,items=[AgendaItem](),offset=0,monthShift=0
private var cachedDay=0,minute=0,checkedAt = -1
private let exampleTasks=["09:30 Team check-in","Print the drawings","14:00 Studio visit","Pick up groceries"]
private func loadAgenda() {
    do {
        let db=try PacificPreferences(root:"/run/native-data")
        if let saved=try db.values(agendaDomain)["items"] {
            guard case .array(let values)=saved else {throw PreferenceError.invalidValue}
            let restored=values.compactMap(AgendaItem.init)
            guard restored.count==values.count else {throw PreferenceError.invalidValue}
            items=restored
        }
        agendaDB=db
    } catch {complain("Couldn’t read Reminders. Your saved list was left unchanged.")}
}
private func replaceItems(_ changed:[AgendaItem])->String? {
    guard let db=agendaDB else {return "Reminders is unavailable."}
    guard changed.count<=256 else {return "Remove a completed item before adding another."}
    let ordered=changed.sorted{($0.done ? 1:0,$0.day,$0.minutes ?? 1440)<($1.done ? 1:0,$1.day,$1.minutes ?? 1440)}
    do {
        try db.update(agendaDomain){values in
            let old=values["items"] ?? .array([])
            guard old == .array(items.map{$0.value}) else {throw PreferenceError.conflict}
            values["items"] = .array(ordered.map{$0.value})
        }
        items=ordered;offset=0;dirty()
        return nil
    } catch PreferenceError.conflict {
        loadAgenda()
        return "Your reminders changed elsewhere. Try again."
    } catch {return "Couldn’t save your reminders. Check available disk space."}
}

var agendaToday:Int {cachedDay}
func agendaTick() {
    let now=time(nil)
    if checkedAt==now/60 {return}
    let first=checkedAt<0
    checkedAt=now/60
    if first {loadAgenda()}
    var stamp=now,local=tm()
    localtime_r(&stamp,&local)
    cachedDay=Int(local.tm_year+1900)*10000+Int(local.tm_mon+1)*100+Int(local.tm_mday)
    minute=Int(local.tm_hour)*60+Int(local.tm_min)
    for task in items where !task.done && task.day==cachedDay && task.minutes==minute {
        postNotice("Reminders",task.title,"agenda")
    }
}
private func dateTitle(_ day:Int)->String {
    var t=tm(),buf=[CChar](repeating:0,count:64)
    t.tm_year=Int32(day/10000-1900);t.tm_mon=Int32(day/100%100-1);t.tm_mday=Int32(day%100)
    t.tm_hour=12;t.tm_isdst = -1
    _=mktime(&t)
    strftime(&buf,64,on("dayFirst") ? "%-d %b":"%b %-d",&t)
    return String(cString:buf)
}
func upcoming()->[(offset:Int,element:AgendaItem)] {
    items.enumerated().filter{!$0.element.done && $0.element.day==cachedDay}
}
func openReminder(_ name:String) {
    if let i=items.firstIndex(where:{!$0.done && $0.title==name}) {editReminder(day:items[i].day,index:i)}
    else {popup("date")}
}
var widgetReminders:[(Int,AgendaItem)] {items.enumerated().filter{!$0.element.done}}
func completion(_ i:Int) {
    var changed=items;changed[i].done.toggle()
    if let message=replaceItems(changed){complain(message)}
}
func editReminder(day:Int,index:Int?=nil) {
    let title=index==nil ? "New Reminder":"Edit Reminder"
    let initial=index.map{items[$0].text} ?? ""
    let extra:(name:String,run:()->Void)?=index.map{i in (items[i].done ? "Reopen":"Complete",{completion(i)})}
    showPrompt(title,dateTitle(day)+"   ·   Optional 24-hour time, e.g. 14:30 Studio visit",index==nil ? "Add":"Save",initial,over:"",extra:extra){input in
        guard let task=AgendaItem(input,day:day,done:index.map{items[$0].done} ?? false) else {return "Enter a title with an optional time such as 14:30."}
        var next=items
        if let i=index {next[i]=task} else {next.append(task)}
        return replaceItems(next)
    }
}
extension WidgetSurface {
    private func tool(_ x:Int,_ y:Int,_ icon:String,_ action:@escaping ()->Void) {
        let r=layout.rect(x-27,y-27,54,54)
        if !sample && control(r,action) {gpu.rect(r,accent,size(18),0.14)}
        symbol(icon,r.cx,r.cy,size(32),usesInk ? fg:night ? 0x80bcff:0x0767c6)
    }
    func monthView() {
        let red=usesInk ? fg:night ? 0xff766d:0xd73938
        let month=WidgetMonth(now:time(nil),delta:sample ? 0:monthShift,monday:on("monday"))
        var first=month.first,buf=[CChar](repeating:0,count:64)
        strftime(&buf,64,"%B %Y",&first)
        type(String(cString:buf),28,43,30,.bold,red)
        if !sample {control(layout.rect(12,79,140,54)){monthShift=0}}
        let start=on("monday") ? 1:0
        for i in 0..<7 {
            type(["S","M","T","W","T","F","S"][(i+start)%7],60+80*i,139,21,.semibold,dim,1)
        }
        let dates=sample ? Set([5,11,16,23,27]):Set(items.filter{!$0.done && $0.day/100==month.key(1)/100}.map{$0.day%100})
        for n in 1...month.days {
            let k=month.offset+n-1,x=60+80*(k%7),y=180+42*(k/7)
            let r=layout.rect(x-37,y-21,74,42)
            let hover = !sample && control(r){editReminder(day:month.key(n))}
            if n==month.today || hover {
                gpu.rect(layout.rect(x-20,y-20,40,40),n==month.today ? red:accent,size(20))
            }
            let weekend=[0,6].contains((k+start)%7)
            type(String(n),x,y,24,.medium,n==month.today || hover ? 0xffffff:weekend ? dim:fg,1)
            if dates.contains(n) {gpu.rect(layout.rect(x+22,y-4,8,8),red,size(4))}
        }
        type("Today",28,100,23,.semibold,usesInk ? fg:night ? 0x80bcff:0x0767c6)
        tool(472,100,"back"){monthShift=max(-120,monthShift-1)}
        tool(552,100,"forward"){monthShift=min(120,monthShift+1)}
        rule(419)
        let next=items.first{!$0.done && ($0.day>cachedDay || ($0.day==cachedDay && ($0.minutes ?? 1440)>=minute))}
        var label="Select a date to add a reminder"
        if sample {label="14:00   Studio visit"}
        else if let next {
            let when=next.day==cachedDay ? next.minutes.map{$0==minute ? "Now":"In \($0-minute) min"} ?? "Today":dateTitle(next.day)
            label=when+"   "+next.text
        }
        lineText(label,28,454,480,24,.medium)
        if !sample,let next {control(layout.rect(20,422,480,60)){editReminder(day:next.day,index:items.firstIndex(of:next))}}
        tool(548,454,"plus"){editReminder(day:cachedDay)}
    }

    func reminderList() {
        let list=sample ? exampleTasks.enumerated().compactMap{AgendaItem($0.element,day:cachedDay,done:$0.offset==1)}:items
        let color=usesInk ? fg:night ? 0xb39aff:0x6745c6
        type("Reminders",28,43,30,.bold,color)
        type("\(list.filter{!$0.done}.count) open",570,43,24,.semibold,dim,2)
        if list.isEmpty {type("No reminders yet",300,189,28,.medium,dim,1)}
        let start=sample ? 0:min(offset,max(0,list.count-1))
        for i in start..<min(start+4,list.count) {
            let t=list[i],y=108+56*(i-start)
            let check=layout.rect(30,y-16,32,32)
            gpu.outline(check,size(16),color)
            if t.done {
                gpu.rect(check,color,size(16));symbol("check-heavy",check.cx,check.cy,size(24),0xffffff)
            }
            lineText(t.title,83,y,315,25,.medium,t.done ? dim:fg)
            let due=t.day==cachedDay ? t.minutes==nil ? "Today":t.timeText:dateTitle(t.day)
            let overdue = !sample && (t.day<cachedDay || t.day==cachedDay && (t.minutes ?? 1440)<minute)
            type(due,512,y,21,.medium,overdue && !t.done ? (usesInk ? 0x520000:0xe44e44):dim,2)
            if !sample {
                control(layout.rect(13,y-26,64,52)){completion(i)}
                control(layout.rect(80,y-26,433,52)){editReminder(day:t.day,index:i)}
            }
            if t.done {
                tool(551,y,"minus"){
                    ask("Delete reminder?",t.title,over:"",["Delete","Cancel"],destroys:true){choice,_ in
                        if choice==0 {
                            var next=items;next.remove(at:i)
                            if let message=replaceItems(next){complain(message)}
                        }
                    }
                }
            }
        }
        rule(313)
        let add=layout.rect(12,317,350,58)
        if !sample && control(add,{editReminder(day:cachedDay)}) {gpu.rect(add,accent,size(15),0.10)}
        type("+  New Reminder",28,346,25,.semibold,usesInk ? fg:night ? 0x80bcff:0x0767c6)
        if list.count>4 {
            type("\(start/4+1) / \((list.count+3)/4)",440,346,22,.medium,dim,2)
            tool(482,346,"back"){offset=start>=4 ? start-4:(list.count-1)/4*4}
            tool(550,346,"forward"){offset=start+4>=list.count ? 0:start+4}
        }
    }
}
