import PacificNativeKit

private enum ColorTarget:String {
    case terminal="Terminal Color",frame="Frame Color",stroke="Active Window Stroke",bar="Menu Bar Tint",wallpaper="Wallpaper Color",player="Player Color"
}
private var target=ColorTarget.frame,colorWell=0
func chooseTerminalColor(_ index:Int,_ color:Int) {
    target = .terminal;colorWell=index;pick(color);popup("frameColor")
}
func choosePlayerColor(_ index:Int,_ color:Int) {
    target = .player;colorWell=index;pick(color);popup("frameColor")
}
func chooseStrokeColor(_ color:Int) {target = .stroke;pick(color);popup("frameColor")}
func chooseBarTint(_ color:Int) {target = .bar;pick(color);popup("frameColor")}
func chooseWallpaperColor(_ color:Int) {target = .wallpaper;pick(color);popup("frameColor")}
private var rgb=0,hex="",selected=true,ramp=SaturationRamp(0),saturation=0
private let swatches=[0xf55555,0xff923a,0xffce40,0x54c76a,0x21b5b0,0x3699f5,0x575ad8,0xaf63ea,0xe556a4,0x737880,0x22252b,0xffffff]

private func pick(_ color:Int,level:Int?=nil) {
    rgb=color
    if let level {saturation=level}
    else {ramp=SaturationRamp(color);saturation=ramp.percent}
    hex=String(String(0x1000000|rgb,radix:16,uppercase:true).suffix(6))
    selected=true
}

func frameColorWell(_ cell:Box,_ custom:Bool) {
    let box=Box(cell.cx-12,cell.cy-12,24,24)
    let over=button(cell){
        target = .frame;pick(frameAppearance.base.tint.rgb)
        popup("frameColor")
    }
    if custom || over {gpu.outline(box.inset(-3),15,custom ? tint:muted)}
    for (i,offset) in [(0,-9),(6,-6),(9,0),(6,6),(0,9),(-6,6),(-9,0),(-6,-6)].enumerated() {
        gpu.rect(Box(box.cx+offset.0-4,box.cy+offset.1-4,8,8),swatches[i],4)
    }
    let center=custom ? frameAppearance.base.fallback:colors.field.rgb
    gpu.rect(box.inset(4),center,8)
    symbol("plus",box.cx,box.cy,12,MenuColors.luminance(center)>0.179 ? 0:0xffffff)
}

private func applyColor() {
    guard hex.count==6,let value=Int(hex,radix:16) else {return}
    switch target {
    case .terminal:setTerminalColor(colorWell,value)
    case .player:setPlayerColor(colorWell,value)
    case .stroke:selectStrokeColor(value)
    case .wallpaper:
        choosePaper(SolidWallpaper(rgb:value).id)
        scroll=0
    case .bar:
        prefs["bar.color"]=hex;barBackground=true
        if BarStyle().strength==0 {prefs["bar.strength"]="65"}
    case .frame:
        guard let theme=TitleBarTheme.resolve("GrayAcrylic",acrylicColor:"#"+hex),let color=theme.customTint else {return}
        selectFrameColor(color)
    }
    overlay=target == .terminal ? "terminalProfiles":""
}

func frameColorKey(_ key:Int32,_ code:Int32,_ command:Bool) {
    defer {dirty()}
    if key==0xff1b {overlay=target == .terminal ? "terminalProfiles":"";return}
    if key==0xff0d {applyColor();return}
    if command && key==97 {selected=true;return}
    if command && key==99 {pasteboard="#"+hex;return}
    if key==0xff08 || key==0xffff {
        if selected {hex=""} else if !hex.isEmpty {hex.removeLast()}
    } else if command {
        guard key==118 else {return}
        let value=pasteboard.filter{!$0.isWhitespace}
        let digits=value.hasPrefix("#") ? String(value.dropFirst()):value
        guard digits.count==6,digits.allSatisfy(\.isHexDigit) else {return}
        hex=digits.uppercased()
    } else {
        guard let scalar=Unicode.Scalar(Int(code)),scalar.isASCII else {return}
        if scalar=="#" {hex=""}
        else if Character(scalar).isHexDigit {
            if selected {hex=""}
            if hex.count<6 {hex+=String(scalar).uppercased()}
        } else {return}
    }
    if hex.count==6,let color=Int(hex,radix:16) {pick(color)}
    selected=false
}

func frameColorPicker() {
    let parent=windowBox(target == .terminal ? page:target == .player ? "player":"settings") ?? full
    let b=DesktopLayout.constrained(Box(parent.cx-191,parent.cy-178,382,356),to:full)
    button(full){overlay=target == .terminal ? "terminalProfiles":""}
    gpu.rect(full,0,0,0.20)
    sheet(b);button(b){}
    gpu.text(target.rawValue,b.x+20,b.y+24,16,ink,face:.bold)
    let sample=b.child(20,48,b.w-40,44)
    let fill=target == .stroke ? frameAppearance.material.fallback:rgb
    let fg=MenuColors.luminance(fill)>0.179 ? 0:0xffffff
    gpu.rect(sample,fill,9)
    if target == .stroke {
        gpu.outline(sample,9,rgb)
        gpu.outline(sample.inset(1),8,rgb)
    } else {gpu.outline(sample,9,ink,0.16)}
    if target == .player || target == .terminal {
        gpu.text("#"+hex,sample.cx,sample.cy,14,fg,center:true,face:.mono)
    } else if target == .wallpaper {
        gpu.text("Desktop \(activeDesktop)",sample.cx,sample.cy,13,fg,center:true,face:.semibold)
    } else {
        for n in 0..<3 {gpu.rect(sample.child(13+n*16,17,10,10),fg,5,0.82)}
        gpu.text(target == .bar ? "Menu bar preview":"Window preview",sample.x+70,sample.cy,13,fg,face:.semibold)
        symbol("search",sample.right-22,sample.cy,16,fg)
    }
    for (i,color) in swatches.enumerated() {
        let cell=b.child(20+i*29,102,23,23)
        gpu.rect(cell,color,12);gpu.outline(cell,12,ink,0.16)
        let over=button(cell.inset(-3)){pick(color)}
        if over || rgb==color {gpu.outline(cell.inset(-2),14,rgb==color ? tint:muted)}
    }
    func channel(_ i:Int,_ name:String,_ value:Int,_ maximum:Int,_ color:@escaping (Int)->Int) {
        let track=b.child(102,143+i*34,204,10)
        gpu.text(name,b.x+20,track.cy,13,ink)
        trailing(String(value)+(maximum==100 ? "%":""),b.right-20,track.cy,46)
        for step in 0..<track.w {
            gpu.rect(track.child(step,0,1,track.h),color(step*maximum/(track.w-1)))
        }
        gpu.outline(track,2,ink,0.18)
        let knob=Box(track.x+value*(track.w-1)/maximum-8,track.cy-8,16,16)
        gpu.rect(knob.inset(-1),0,9,0.32);gpu.rect(knob,0xffffff,8)
        slider(track.inset(-8)){pos in
            let next=max(0,min(maximum,((pos-8)*maximum+track.w/2)/(track.w-1)))
            pick(color(next),level:maximum==100 ? next:nil)
        }
    }
    for (i,name) in ["Red","Green","Blue"].enumerated() {
        let shift=16-8*i,base=rgb & ~(255<<shift)
        channel(i,name,(rgb>>shift)&255,255){base|($0<<shift)}
    }
    channel(3,"Saturation",saturation,100,ramp.rgb)
    let field=b.child(102,271,103,26)
    gpu.text("Hex",b.x+20,field.cy,13,ink)
    card(field,6,colors.field.rgb,tint)
    gpu.text("#",field.x+10,field.cy,13,muted)
    let length=gpu.measure(hex,13,face:.mono)
    if selected {gpu.rect(field.child(21,4,length+4,18),tint,3,0.28)}
    else {gpu.rect(field.child(23+length,5,1,16),tint)}
    gpu.text(hex,field.x+23,field.cy,13,ink,face:.mono)
    button(field){selected=true}
    if hex.count != 6 {gpu.text("Enter six hex digits",field.right+10,field.cy,12,muted)}
    smallButton(b.child(b.w-188,312,79,27),"Cancel"){overlay=target == .terminal ? "terminalProfiles":""}
    smallButton(b.child(b.w-99,312,79,27),"Apply",enabled:hex.count==6,primary:true,applyColor)
}
