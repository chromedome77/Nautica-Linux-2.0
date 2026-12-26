import PacificNativeKit

private var barTint=false
func chooseBarTint(_ color:Int) {barTint=true;pick(color);popup("frameColor")}
private var rgb=0,hex="",selected=true
private let swatches=[0xf55555,0xff923a,0xffce40,0x54c76a,0x21b5b0,0x3699f5,0x575ad8,0xaf63ea,0xe556a4,0x737880,0x22252b,0xffffff]

private func pick(_ color:Int) {
    rgb=color
    hex=String(String(0x1000000|rgb,radix:16,uppercase:true).suffix(6))
    selected=true
}

func frameColorWell(_ cell:Box,_ custom:Bool) {
    let box=Box(cell.cx-12,cell.cy-12,24,24)
    let over=button(cell){
        guard let m=titleTheme?.material(dark:dark) else {return}
        barTint=false;pick(m.tint.rgb)
        popup("frameColor")
    }
    if custom || over {gpu.outline(box.inset(-3),15,custom ? tint:muted)}
    for (i,offset) in [(0,-9),(6,-6),(9,0),(6,6),(0,9),(-6,6),(-9,0),(-6,-6)].enumerated() {
        gpu.rect(Box(box.cx+offset.0-4,box.cy+offset.1-4,8,8),swatches[i],4)
    }
    let center=custom ? titleTheme!.material(dark:dark).fallback:colors.field.rgb
    gpu.rect(box.inset(4),center,8)
    symbol("plus",box.cx,box.cy,12,MenuColors.luminance(center)>0.179 ? 0:0xffffff)
}

private func applyColor() {
    guard hex.count==6,let theme=TitleBarTheme.resolve("GrayAcrylic",acrylicColor:"#"+hex),let color=theme.customTint else {return}
    if barTint {
        prefs["bar.color"]=hex;barBackground=true
        if BarStyle().strength==0 {prefs["bar.strength"]="65"}
        overlay="";return
    }
    prefs["frame.GrayAcrylic.color"]=color
    titleTheme=theme
    overlay=""
}

func frameColorKey(_ key:Int32,_ code:Int32,_ command:Bool) {
    defer {dirty()}
    if key==0xff1b {overlay="";return}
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
    selected=false
    if hex.count==6,let color=Int(hex,radix:16) {rgb=color}
}

func frameColorPicker() {
    let parent=windowBox("settings") ?? full
    let b=DesktopLayout.constrained(Box(parent.cx-191,parent.cy-161,382,322),to:full)
    button(full){overlay=""}
    gpu.rect(full,0,0,0.20)
    sheet(b);button(b){}
    gpu.text(barTint ? "Menu Bar Tint":"Frame Color",b.x+20,b.y+24,16,ink,face:.bold)
    let sample=b.child(20,48,b.w-40,44)
    let fg=MenuColors.luminance(rgb)>0.179 ? 0:0xffffff
    gpu.rect(sample,rgb,9)
    gpu.outline(sample,9,ink,0.16)
    for n in 0..<3 {gpu.rect(sample.child(13+n*16,17,10,10),fg,5,0.82)}
    gpu.text(barTint ? "Menu bar preview":"Window preview",sample.x+70,sample.cy,13,fg,face:.semibold)
    symbol("search",sample.right-22,sample.cy,16,fg)
    for (i,color) in swatches.enumerated() {
        let cell=b.child(20+i*29,102,23,23)
        gpu.rect(cell,color,12);gpu.outline(cell,12,ink,0.16)
        let over=button(cell.inset(-3)){pick(color)}
        if over || rgb==color {gpu.outline(cell.inset(-2),14,rgb==color ? tint:muted)}
    }
    for (i,name) in ["Red","Green","Blue"].enumerated() {
        let shift=16-8*i,value=(rgb>>shift)&255,base=rgb & ~(255<<shift)
        let track=b.child(76,143+i*34,232,10)
        gpu.text(name,b.x+20,track.cy,13,ink)
        trailing(String(value),b.right-20,track.cy,44)
        for step in 0..<track.w {
            gpu.rect(track.child(step,0,1,track.h),base|((step*255/(track.w-1))<<shift))
        }
        gpu.outline(track,2,ink,0.18)
        let knob=Box(track.x+value*(track.w-1)/255-8,track.cy-8,16,16)
        gpu.rect(knob.inset(-1),0,9,0.32);gpu.rect(knob,0xffffff,8)
        let hit=track.inset(-8)
        slider(hit){pos in
            let channel=max(0,min(255,((pos-8)*255+track.w/2)/(track.w-1)))
            pick(base|(channel<<shift))
        }
    }
    let field=b.child(76,237,103,26)
    gpu.text("Hex",b.x+20,field.cy,13,ink)
    card(field,6,colors.field.rgb,tint)
    gpu.text("#",field.x+10,field.cy,13,muted)
    let length=gpu.measure(hex,13,face:.mono)
    if selected {gpu.rect(field.child(21,4,length+4,18),tint,3,0.28)}
    else {gpu.rect(field.child(23+length,5,1,16),tint)}
    gpu.text(hex,field.x+23,field.cy,13,ink,face:.mono)
    button(field){selected=true}
    if hex.count != 6 {gpu.text("Enter six hex digits",field.right+10,field.cy,12,muted)}
    smallButton(b.child(b.w-188,278,79,27),"Cancel"){overlay=""}
    smallButton(b.child(b.w-99,278,79,27),"Apply",enabled:hex.count==6,primary:true,applyColor)
}
