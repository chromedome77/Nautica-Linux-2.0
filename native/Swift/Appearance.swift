import PacificNativeKit

private let ranges=["transparency":-15...14,"blur":-4...14,"shade":-20...20]
private func setting(_ key:String)->String {"frame."+(titleTheme?.id ?? "Standard")+"."+key}
func frameAdjustment(_ key:String)->Int {
    guard let range=ranges[key],let value=Int(prefs[setting(key)] ?? ""),range.contains(value) else {return 0}
    return value
}
func chooseTitleTheme(_ theme:TitleBarTheme?) {
    titleTheme=theme
    windowControls=WindowControls(rawValue:prefs[setting("controls")] ?? "") ?? theme?.preferred ?? .monochrome
    if theme==nil {leaveTitleControls()}
}
func themeOptions()->[PrefRow] {
    guard let theme=titleTheme else {return []}
    var rows=[segmented("Window controls",WindowControls.allCases.map{$0.rawValue},windowControls == .color ? 1:0){index in
        windowControls=WindowControls.allCases[index]
        prefs[setting("controls")]=windowControls.rawValue
    }]
    func adjust(_ name:String,_ label:String,_ base:Int,_ unit:String) {
        let limits=ranges[name]!
        let low=name=="transparency" ? max(0,base+limits.lowerBound):base+limits.lowerBound
        rows.append(prefScale(label,max(low,base+frameAdjustment(name)),low,base+limits.upperBound,unit){prefs[setting(name)]=String($0-base)})
    }
    if theme.sigma>0 {
        adjust("transparency","Transparency",Int(((1-theme.material(dark:dark).tint.opacity)*100).rounded()),"%")
        adjust("blur","Blur",Int(theme.sigma)," pt")
    }
    adjust("shade","Gray tint",0,"%")
    rows.append(prefSwitch("Hide controls when viewing images",borderless,toggleBorderless))
    rows.append(prefAction("Title bar actions","Customize…"){customizeTitles()})
    rows.append(prefAction("Theme settings","Restore Defaults"){
        for name in Array(ranges.keys)+["controls"] {prefs[setting(name)]=nil}
        windowControls=theme.preferred
    })
    return rows
}

func appearanceChoices(_ b:Box) {
    let group=b.child(0,0,b.w,320)
    card(group,10,tile,colors.s_line.rgb)
    gpu.text("Title bar theme",b.x+15,b.y+23,14,ink,face:.semibold)
    let picker=b.child(b.w-189,10,174,27)
    let choices:[TitleBarTheme?]=[nil]+TitleBarTheme.catalog
    let hovered=button(picker){
        titlePopup(picker,choices.map{theme in
            MenuItem(theme?.name ?? "Standard",checked:theme?.id==titleTheme?.id){chooseTitleTheme(theme)}
        })
    }
    card(picker,7,colors.key.rgb,hovered ? tint:colors.keyline.rgb)
    gpu.text(titleTheme?.name ?? "Standard",picker.x+11,picker.cy,13,ink,face:.medium)
    gpu.rect(picker.child(picker.w-22,4,18,19),0x0867d9,5)
    symbol("down",picker.right-13,picker.cy,11,0xffffff)
    let scene=b.child(12,47,b.w-24,216)
    gpu.clipped(scene){themePreview(scene)}
    segmented("Appearance",["Light","Dark"],dark ? 1:0){dark=$0==1}(b.child(0,267,b.w,51))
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
            gpu.paint(b,colors.bar,corner)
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
