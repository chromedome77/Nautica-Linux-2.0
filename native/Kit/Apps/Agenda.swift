import Glibc

public struct WidgetMonth {
    public let first:tm,days:Int,offset:Int,today:Int
    public init(now:Int,delta:Int,monday:Bool) {
        var stamp=now,local=tm()
        localtime_r(&stamp,&local)
        today=delta==0 ? Int(local.tm_mday):0
        local.tm_mon+=Int32(max(-1200,min(1200,delta)))
        local.tm_mday=1;local.tm_hour=12;local.tm_min=0;local.tm_sec=0;local.tm_isdst = -1
        _=mktime(&local)
        first=local
        offset=(Int(local.tm_wday)+(monday ? 6:0))%7
        local.tm_mon+=1;local.tm_mday=0;local.tm_isdst = -1
        _=mktime(&local)
        days=Int(local.tm_mday)
    }
    public func key(_ day:Int)->Int {(Int(first.tm_year)+1900)*10000+(Int(first.tm_mon)+1)*100+day}
}

public struct AgendaItem:Equatable {
    public let day:Int,minutes:Int?,title:String
    public var done:Bool
    public init?(_ input:String,day:Int,done:Bool=false) {
        let words=input.split(whereSeparator:{$0.isWhitespace})
        guard let first=words.first, input.utf8.count<=512,day>=19000101,day<=99991231 else {return nil}
        var date=tm()
        date.tm_year=Int32(day/10000-1900);date.tm_mon=Int32(day/100%100-1);date.tm_mday=Int32(day%100)
        date.tm_hour=12;date.tm_isdst = -1
        _=mktime(&date)
        guard Int(date.tm_year)+1900==day/10000,Int(date.tm_mon)+1==day/100%100,Int(date.tm_mday)==day%100 else {return nil}
        if first.first?.isNumber==true,first.contains(":") {
            let parts=first.split(separator:":",omittingEmptySubsequences:false)
            guard parts.count==2,parts[0].count<=2,parts[1].count==2,
                  let h=Int(parts[0]),let m=Int(parts[1]),(0...23).contains(h),(0...59).contains(m),words.count>1 else {return nil}
            minutes=h*60+m
            title=words.dropFirst().joined(separator:" ")
        } else {minutes=nil;title=words.joined(separator:" ")}
        self.done=done;self.day=day
    }
    public var timeText:String {
        guard let t=minutes else {return ""}
        return String(t/60)+":"+(t%60<10 ? "0":"")+String(t%60)
    }
    public var text:String {minutes==nil ? title:timeText+" "+title}
    public var value:PropertyValue {.array([.integer(day),.string(text),.boolean(done)])}
    public init?(_ value:PropertyValue) {
        guard case .array(let a)=value,a.count==3,case .integer(let day)=a[0],
              case .string(let title)=a[1],case .boolean(let done)=a[2] else {return nil}
        self.init(title,day:day,done:done)
    }
}
