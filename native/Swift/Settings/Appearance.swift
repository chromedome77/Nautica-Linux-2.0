import PacificNativeKit

private let ranges=["transparency":-15...14,"blur":-4...14,"shade":-20...20]
private func setting(_ key:String)->String {"frame."+(titleTheme?.id ?? "Standard")+"."+key}
func frameAdjustment(_ key:String)->Int {
    guard let range=ranges[key],let value=Int(prefs[setting(key)] ?? ""),range.contains(value) else {return 0}
    return value
}
func chooseTitleTheme(_ id:String?) {
    titleTheme=TitleBarTheme.styled(id,color:prefs["frame."+(id ?? "Standard")+".color"])
    windowControls=WindowControls(rawValue:prefs[setting("controls")] ?? "") ?? titleTheme?.preferred ?? .monochrome
    if titleTheme==nil {leaveTitleControls()}
}
func selectFrameColor(_ color:String?) {
    prefs[setting("color")]=color=="Neutral" ? nil:color
    titleTheme=TitleBarTheme.styled(titleTheme?.id,color:color)
}
var framePalette:TitleBarTheme? {
    if let theme=titleTheme {return theme}
    guard let value=prefs["frame.Standard.color"] else {return nil}
    return TitleBarTheme.resolve("GrayAcrylic",acrylicColor:value)
}
func frameOverride()->String? {
    guard let palette=framePalette else {return nil}
    if titleTheme?.id==TitleBarTheme.neutralAcrylic.id {return palette.customTint}
    guard palette.acrylicColor != nil else {return nil}
    let rgb=palette.material(dark:dark).fallback
    return "#"+String(String(0x1000000|rgb,radix:16,uppercase:true).suffix(6))
}
/// Standard windows have integrated toolbars and their own backgrounds. Keep the controls readable.
func standardFrame(_ b:Box,_ radius:Int) {
    guard !compactFrames,let color=framePalette?.material(dark:dark).fallback else {return}
    if !on("contrast") {
        gpu.clipped(b.child(0,0,b.w,Metric.titleHeight)){gpu.rect(b,color,radius,dark ? 0.15:0.2)}
    }
    for i in 0...1 {gpu.outline(b.inset(i),max(1,radius-i),color)}
}
func themeOptions()->[PrefRow] {
    let color=framePalette?.acrylicColor ?? "Neutral"
    let picker=resettable(frameColors(color),color != "Neutral"){selectFrameColor(nil)}
    guard let theme=titleTheme else {return [picker]}
    let controls=segmented("Window controls",WindowControls.allCases.map{$0.rawValue},windowControls == .color ? 1:0){index in
        windowControls=WindowControls.allCases[index]
        prefs[setting("controls")]=windowControls.rawValue
    }
    var rows=[picker,resettable(controls,windowControls != theme.preferred){
        prefs[setting("controls")]=nil
        windowControls=theme.preferred
    }]
    func adjust(_ name:String,_ label:String,_ base:Int,_ unit:String) {
        let limits=ranges[name]!
        let low=name=="transparency" ? max(0,base+limits.lowerBound):base+limits.lowerBound
        let offset=frameAdjustment(name)
        let scale=prefScale(label,max(low,base+offset),low,base+limits.upperBound,unit){prefs[setting(name)]=String($0-base)}
        rows.append(resettable(scale,offset != 0){prefs[setting(name)]=nil})
    }
    if theme.sigma>0 {
        adjust("transparency","Transparency",Int(((1-theme.material(dark:dark).tint.opacity)*100).rounded()),"%")
        adjust("blur","Blur",Int(theme.sigma)," pt")
    }
    adjust("shade","Shade",0,"%")
    rows.append(prefSwitch("Hide controls when viewing images",borderless,default:false,toggleBorderless))
    rows.append(prefAction("Title bar actions","Customize…"){customizeTitles()})
    rows.append(prefAction("Theme settings","Restore Defaults"){
        for name in Array(ranges.keys)+["controls","color"] {prefs[setting(name)]=nil}
        chooseTitleTheme(theme.id)
    })
    return rows
}

private func frameColors(_ selected:String)->PrefRow {
    {r in
        gpu.text("Frame color",r.x+13,r.cy,13,ink)
        let choices=TitleBarTheme.acrylics
        let pitch=min(47,(r.w-184)/(choices.count+1)),start=r.right-8-pitch*(choices.count+1)
        frameColorWell(Box(start+choices.count*pitch,r.cy-19,pitch,38),selected.hasPrefix("#"))
        var label=selected
        for (i,theme) in choices.enumerated() {
            let cell=Box(start+i*pitch,r.cy-19,pitch,38)
            let swatch=cell.inset(6),m=theme.material(dark:dark)
            let hover=button(cell){selectFrameColor(theme.acrylicColor)}
            if hover,let color=theme.acrylicColor {label=color}
            if theme.acrylicColor==selected {gpu.rect(swatch.inset(-4),0x087aff,9)}
            else if hover {gpu.rect(swatch.inset(-4),ink,9,0.18)}
            gpu.rect(swatch.inset(-2),tile,7)
            gpu.rect(swatch,m.fallback,5)
            gpu.outline(swatch,5,m.text,0.19)
            for n in 0..<3 {gpu.rect(swatch.child(4+n*5,4,3,3),m.fill,2)}
            gpu.rect(swatch.child(3,10,swatch.w-6,13),colors.pane.rgb,3)
        }
        trailing(label,start-8,r.cy,start-r.x-104)
    }
}

func appearanceChoices(_ b:Box) {
    let group=b.child(0,0,b.w,320)
    card(group,10,tile,colors.s_line.rgb)
    gpu.text("Title bar theme",b.x+15,b.y+23,14,ink,face:.semibold)
    let header=resetSpace(b.child(0,0,b.w,47),compactFrames){chooseTitleTheme(nil)}
    let picker=header.child(header.w-189,10,174,27)
    let choices:[TitleBarTheme?]=[nil]+TitleBarTheme.catalog
    let hovered=button(picker){
        titlePopup(picker,choices.map{theme in
            MenuItem(theme?.name ?? "Standard",checked:theme?.id==titleTheme?.id){chooseTitleTheme(theme?.id)}
        })
    }
    card(picker,7,colors.key.rgb,hovered ? tint:colors.keyline.rgb)
    gpu.text(titleTheme?.name ?? "Standard",picker.x+11,picker.cy,13,ink,face:.medium)
    gpu.rect(picker.child(picker.w-22,4,18,19),0x0867d9,5)
    symbol("down",picker.right-13,picker.cy,11,0xffffff)
    let scene=b.child(12,47,b.w-24,216)
    gpu.clipped(scene){themePreview(scene)}
    let footer=b.child(0,267,b.w,51)
    logoGalleryButton(footer)
    segmented("Mode",["Light","Dark"],dark ? 1:0,default:nativePrefs.inherited["dark"]=="0" ? 0:1){dark=$0==1}(footer.child(footer.w-298,0,298,footer.h))
}

private func themePreview(_ scene:Box) {
    gpu.rect(scene,dark ? 0x254361:0x93c2d6,10)
    gpu.thumbnail(max(0,gpu.wallpaperID),scene,10)
    let left=scene.child(14,13,scene.w*60/100,170)
    let right=scene.child(scene.w*42/100,49,scene.w*58/100-14,152)
    func sample(_ b:Box,_ name:String,_ viewer:Bool)->Box {
        let bar=DiminutiveTitleBar(b,threeControls:true,tools:2)
        let theme=titleTheme
        let corner=theme==nil ? 10:17
        titleShadow(b,corner,active:viewer)
        if let theme {
            gpu.titleMaterial(b,corner,theme)
            _=titleMarks(theme,bar,windowControls,viewer,[.close,.minimize,.enter])
        } else {
            gpu.paint(b,colors.bar,corner);standardFrame(b,corner)
            for i in 0..<3 {gpu.light(i,viewer ? "on":dark ? "dark":"light",b.x+17+20*i,b.y+15,12)}
        }
        let color=theme?.material(dark:dark).text ?? ink
        gpu.text(name,bar.title.x,bar.title.cy,12,color,limit:bar.title.w,face:.bold)
        for (i,box) in bar.tools.enumerated() {symbol((viewer ? ["share","eye"]:["search","grid"])[i],box.cx,box.cy,14,color)}
        let content=theme==nil ? b.child(1,31,b.w-2,b.h-32):bar.content
        gpu.paint(content,colors.pane,theme==nil ? 8:11)
        return content
    }
    let files=sample(left,"Finder",false)
    for (i,item) in ["Projects","Coastline.jpeg"].enumerated() {
        let row=files.child(6,6+i*26,files.w-12,25)
        if i==1 {gpu.rect(row,0x0867d9,5)}
        symbol(i==0 ? "folder":"pictures",row.x+14,row.cy,15,i==1 ? 0xffffff:tint)
        gpu.text(item,row.x+29,row.cy,11,i==1 ? 0xffffff:ink)
    }
    let photo=sample(right,"Quick Look",true)
    gpu.thumbnail(dark ? 1:0,photo,11)
    let dialog=scene.child(36,113,191,88)
    alertPanel(dialog)
    gpu.text("Save changes?",dialog.x+14,dialog.y+18,13,ink,face:.bold)
    gpu.text("Field Notes.rtf",dialog.x+14,dialog.y+36,11,muted)
    for (i,name) in ["Cancel","Save"].enumerated() {
        let r=dialog.child(39+i*71,54,65,23)
        if i==1 {gpu.rect(r,0x0867d9,8)} else {card(r,8,colors.key.rgb,colors.keyline.rgb)}
        gpu.text(name,r.cx,r.cy,12,i==1 ? 0xffffff:ink,center:true,face:.medium)
    }
}
