import PacificNativeKit
import Glibc

struct Forecast {
    let id:Int, temperature:Int,code:Int, high:Int,low:Int
    let hourly:[(Int,Int,Int)]
    var humidity=0,wind=0,chance=0
    var week=[(day:Int,code:Int,low:Int,high:Int)]()
    var condition:String {
        switch code {
        case 0:return "Clear"
        case 1,2:return "Partly Cloudy"
        case 3:return "Cloudy"
        case 45,48:return "Fog"
        case 71...77,85,86:return "Snow"
        case 95...99:return "Thunderstorms"
        default:return "Rain"
        }
    }
    static func icon(_ code:Int)->String {
        switch code {
        case 0:return "brightness"
        case 1,2:return "conditions"
        case 3,45,48:return "cloud"
        case 71...77,85,86:return "snow"
        default:return "rain"
        }
    }
}
let exampleWeather=[56,56,57,56].enumerated().map{Forecast(id:$0.offset,temperature:$0.element,code:3,high:59,low:43,hourly:[(17,56,3),(18,55,3),(19,54,3),(20,54,3),(21,53,3)],humidity:72,wind:9,chance:25,
    week:[(0,3,43,59),(1,2,46,61),(2,0,48,64),(3,1,46,62),(4,61,43,55),(5,3,47,57),(6,0,49,63)])}
var widgetCities=false
var locations=["Garment District","Upper West Side","New York","Brooklyn"]
var liveWeather=[Forecast](),chosenPlaces=[0,1,2,3],weatherEnabled=false,weatherStatus="",cityIndex=0,weatherCelsius=false
var powerLevel:Int?,powerStatus="",observedAt=0,forecastStamp=0
func degrees(_ f:Int)->String {
    String(weatherCelsius ? Int((Double(f-32)*5/9).rounded()):f)+"°"
}
func weatherSetup() {
    let names=readRows("/run/forecast/places").compactMap{$0.count==2 ? $0[1]:nil}
    if names.count>=4 {locations=names}
}
/// Four places mean that live forecasts are on. Before they were a preference, they had a file of their own.
func restoreWeather(_ value:String?) {
    let saved=(value ?? volume.load("Weather.txt") ?? "").split(separator:",").compactMap{Int($0)}.filter{locations.indices.contains($0)}
    if saved.count==4 && Set(saved).count==4 {chosenPlaces=saved;weatherEnabled=true}
    readConditions()
}
func commitWeather(_ new:[Int],_ enabled:Bool) {
    chosenPlaces=new;weatherEnabled=enabled;liveWeather=[];observedAt=0;cityIndex=0
    nativePrefs.changed()
    readConditions();dirty()
}
func readConditions() {
    let now=time(nil)
    if now-observedAt<5 {return}
    observedAt=now
    powerLevel=readRows("/run/power/level").first?.first.flatMap{Int($0)}.flatMap{(0...100).contains($0) ? $0:nil}
    powerStatus=readRows("/run/power/status").first?.first ?? ""
    if !weatherEnabled {weatherStatus="Live forecasts are off";return}
    let rows=readRows("/run/forecast/current")
    var result=[Forecast]()
    for row in rows {
        let v=row.compactMap{Int($0)}
        guard v.count==row.count,[21,52].contains(v.count),locations.indices.contains(v[0]) else {continue}
        let hours=stride(from:6,to:21,by:3).map{(v[$0],v[$0+1],v[$0+2])}
        forecastStamp=v[1]
        var forecast=Forecast(id:v[0],temperature:v[2],code:v[3],high:v[4],low:v[5],hourly:hours)
        if v.count==52 {
            forecast.humidity=v[21];forecast.wind=v[22];forecast.chance=v[23]
            for i in stride(from:24,to:52,by:4) where (0...6).contains(v[i]) {
                forecast.week.append((v[i],v[i+1],v[i+2],v[i+3]))
            }
            if forecast.week.count != 7 {forecast.week=[]}
        }
        result.append(forecast)
    }
    if result.map({$0.id})==chosenPlaces {liveWeather=result}
    if now-forecastStamp>3600 {liveWeather=[]}
    weatherStatus=rows.first?.first=="error" ? "Forecast unavailable":liveWeather.isEmpty ? "Updating forecast…":"Updated \(max(0,(now-forecastStamp)/60)) min ago"
}
func weatherWindow(_ b:Box) {
    let side=min(227,b.w/3)
    gpu.paint(b,colors.pane,10)
    gpu.clipped(b.child(0,0,side,b.h)){if compactFrames {gpu.rect(b,dark ? 0x2b2c30:0xe8e9ed)} else {gpu.frost(b,10);gpu.paint(b,colors.side,10)}}
    if !compactFrames {
    gpu.text("Weather",b.x+85,b.y+26,15,ink,true)
    let unit=b.child(b.w-93,14,72,28)
    action(unit,weatherCelsius ? "°C / °F":"°F / °C"){weatherCelsius.toggle()}
    }
    for (i,id) in chosenPlaces.enumerated() {
        let row=b.child(10,60+58*i,side-20,52)
        let on=cityIndex==i
        if on {gpu.rect(row,tint,9)}
        gpu.text(gpu.fitted(locations[id],row.w-28,13),row.x+12,row.y+15,13,on ? 0xffffff:ink,true)
        gpu.text(liveWeather.indices.contains(i) ? liveWeather[i].condition:"—",row.x+12,row.y+35,12,on ? 0xffffff:muted)
        if liveWeather.indices.contains(i) {gpu.text(degrees(liveWeather[i].temperature),row.right-48,row.y+34,15,on ? 0xffffff:ink)}
        button(row){cityIndex=i}
    }
    action(b.child(12,304,side-24,28),"Change Location…"){popup("location",b.x+side-12,b.y+76)}
    let heading=min(65,max(40,b.h-417))
    let pane=b.child(side+20,heading,b.w-side-40,b.h-heading-17)
    let compact=pane.h<393
    let cx=pane.cx
    gpu.text(locations[chosenPlaces[cityIndex]],cx,pane.y+(compact ? 22:30),24,ink,true,center:true)
    if liveWeather.indices.contains(cityIndex) {
        let weather=liveWeather[cityIndex]
        gpu.text(degrees(weather.temperature),cx,pane.y+(compact ? 62:92),compact ? 38:58,ink,center:true)
        gpu.text(weather.condition+"    H:"+degrees(weather.high)+"  L:"+degrees(weather.low),cx,pane.y+(compact ? 98:145),15,ink,center:true)
        for (i,entry) in weather.hourly.enumerated() {
            let x=pane.x+pane.w*(2*i+1)/10
            gpu.text(hourText(entry.0),x,pane.y+(compact ? 133:193),13,ink,true,center:true)
            gpu.icon("control-"+Forecast.icon(entry.2),x,pane.y+(compact ? 163:228),32,ink)
            gpu.text(degrees(entry.1),x,pane.y+(compact ? 193:264),15,ink,center:true)
        }
    } else {
        gpu.icon("weather",cx,pane.y+(compact ? 77:115),compact ? 62:92)
        gpu.text("Live forecasts use the four locations in the sidebar.",cx,pane.y+(compact ? 131:200),13,ink,center:true)
        gpu.text("Open-Meteo receives their coordinates every 30 minutes.",cx,pane.y+(compact ? 153:222),13,muted,center:true)
        action(Box(cx-82,pane.y+(compact ? 177:250),164,30),"Preview Forecast"){showGallery(.weather)}
    }
    gpu.text(weatherStatus,cx,pane.bottom-91,13,muted,center:true)
    action(Box(cx-100,pane.bottom-69,200,30),weatherEnabled ? "Turn Off Live Forecasts":"Turn On Live Forecasts"){commitWeather(chosenPlaces,!weatherEnabled)}
    gpu.text("Weather data by Open-Meteo.com  ·  CC BY 4.0",cx,pane.bottom-14,12,muted,center:true)
}
func hourText(_ h:Int)->String {String(h%12==0 ? 12:h%12)+(h<12 ? "AM":"PM")}
