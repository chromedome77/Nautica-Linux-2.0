import PacificNativeKit

private func setting(_ key:String)->String {FrameAppearance.prefix(titleTheme)+key}
func chooseTitleTheme(_ id:String?) {
    titleTheme=TitleBarTheme.styled(id,color:prefs["frame."+(id ?? "Standard")+".color"])
    windowControls=WindowControls(rawValue:prefs[setting("controls")] ?? "") ?? titleTheme?.preferred ?? .monochrome
    if titleTheme==nil {leaveTitleControls()}
}
func selectFrameColor(_ color:String?) {
    prefs[setting("color")]=color=="Neutral" ? nil:color
    titleTheme=TitleBarTheme.styled(titleTheme?.id,color:color)
}
func selectStrokeColor(_ color:Int) {
    prefs[setting("stroke")]=color==0xffffff ? nil:FrameAppearance.hex(color)
    prefs[setting("strokeEnabled")]=color==0xffffff ? "1":nil
}

private func strokeRow(_ style:FrameAppearance)->PrefRow {
    let row:PrefRow={r in
        option(r,"Active window stroke",style.strokeEnabled){
            prefs[setting("strokeEnabled")]=style.strokeEnabled ? "0":style.strokeColor==0xffffff ? "1":nil
        }
        let well=Box(r.right-160,r.cy-13,101,26)
        let hover=button(well){chooseStrokeColor(style.strokeColor)}
        card(well,7,colors.key.rgb,hover ? tint:colors.keyline.rgb)
        let sample=well.child(7,5,16,16)
        gpu.rect(sample,style.strokeColor,5)
        gpu.outline(sample,5,ink,0.22)
        gpu.text(FrameAppearance.hex(style.strokeColor),well.x+29,well.cy,12,ink,face:.mono)
    }
    return resettable(row,prefs[setting("strokeEnabled")] != nil || prefs[setting("stroke")] != nil){
        prefs[setting("stroke")]=nil; prefs[setting("strokeEnabled")]=nil
    }
}

// The slider still moves while these settings keep the frame solid, so say so next to it.
private func solidNotice(_ style:FrameAppearance)->PrefRow? {
    let active=style.overrides(contrast:on("contrast"),reduceTransparency:on("reduceTransparency"))
    if active.isEmpty {return nil}
    let names=active.map{$0.name}.joined(separator:" and ")
    return prefAction("Off while \(names) \(active.count==1 ? "is":"are") on","Turn Off",primary:true){
        for setting in active {prefs[setting.key]="0"}
    }
}

func themeOptions()->[PrefRow] {
    let style=frameAppearance,color=style.palette?.acrylicColor ?? "Neutral"
    let picker=resettable(frameColors(color),color != "Neutral"){selectFrameColor(nil)}
    let shade=prefScale("Dark to light",style.shade,-100,100,"%",gradient:style.base.tint.rgb){
        prefs[setting("shade")] = $0==0 ? nil:String($0)
    }
    let acrylic=prefScale("Acrylic transparency",style.transparency,0,100,"%"){
        prefs[setting("transparency")]=nil
        prefs[setting("acrylic")]=String($0)
    }
    let blur=prefScale("Blur",style.blur,style.baseBlur-4,style.baseBlur+14," pt"){
        prefs[setting("blur")]=String($0-style.baseBlur)
    }
    let size=prefScale("Window button size",style.buttonSize,style.buttonRange.lowerBound,style.buttonRange.upperBound," pt"){
        prefs[setting("buttonSize")] = $0==style.defaultButtonSize ? nil:String($0)
    }
    var rows=[picker,resettable(size,style.buttonSize != style.defaultButtonSize){prefs[setting("buttonSize")]=nil},
              resettable(shade,style.shade != 0){prefs[setting("shade")]=nil},
              resettable(acrylic,prefs[setting("acrylic")] != nil || prefs[setting("transparency")] != nil){
                  prefs[setting("acrylic")]=nil
                  prefs[setting("transparency")]=nil
              },strokeRow(style),resettable(blur,style.blur != style.baseBlur){prefs[setting("blur")]=nil}]
    let notice=solidNotice(style)
    if let notice {rows.insert(notice,at:4)}
    if let theme=titleTheme {
        rows.insert(spacingRow("Button spacing",setting("buttonPitch"),style.buttonPitch,28,24...40),at:2)
        rows.insert(spacingRow("Tool spacing",setting("toolPitch"),style.toolPitch,30,26...48),at:3)
        let controls=segmented("Window controls",WindowControls.allCases.map{$0.rawValue},windowControls == .color ? 1:0){index in
            windowControls=WindowControls.allCases[index]
            prefs[setting("controls")]=windowControls.rawValue
        }
        rows.append(resettable(controls,windowControls != theme.preferred){
            prefs[setting("controls")]=nil
            windowControls=theme.preferred
        })
        rows.append(prefSwitch("Hide controls when viewing images",borderless,default:false,toggleBorderless))
        rows.append(prefAction("Title bar actions","Customize…"){customizeTitles()})
    }
    rows.append(prefAction("Theme settings","Restore Defaults"){
        for name in ["controls","buttonSize","buttonPitch","toolPitch","color","shade","acrylic","transparency","blur","stroke","strokeEnabled"] {prefs[setting(name)]=nil}
        chooseTitleTheme(titleTheme?.id)
    })
    return [barThemesRow(.title,primary:notice==nil)]+rows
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

func systemFontPane(_ b:Box) {
    settingsScroll(b,452){p in
        let group=p.child(0,0,p.w,320)
        card(group,10,tile,colors.s_line.rgb)
        fontSettings(group)
        let note="Changes save automatically and apply to the Native interface."
        gpu.text(gpu.fitted(note,p.w-16,12),p.x+8,p.y+340,12,muted)
        let scales=SettingsGroup(p,1,pitch:45,offset:365)
        scales.draw()
        paneLink("displays","Change the scale of everything")(scales.row(0))
    }
}
private func fontSettings(_ group:Box) {
    let fields=["systemFont","systemFontSize","systemFontWeight"].compactMap{nativePrefs.book.fields[$0]}
    let scope=windowScope("settings")
    let changed=fields.contains{field in prefs[field.key].map{$0 != PreferenceField.text(field.value)} ?? false}
    let done=group.child(group.w-87,11,74,28)
    smallButton(done,"Done",primary:true,id:ControlID(scope,"font.done")){
        if paneHistory.last=="appearance" {stepSettings(0)} else {settingsPage("appearance")}
    }
    smallButton(Box(done.x-157,done.y,148,done.h),"Restore Defaults",enabled:changed,id:ControlID(scope,"font.reset")){
        for field in fields {prefs[field.key]=PreferenceField.text(field.value)}
    }
    gpu.text("Live Preview",group.x+15,done.cy,15,ink,face:.semibold)
    let sample=group.child(13,51,group.w-26,110)
    card(sample,9,colors.key.rgb,colors.keyline.rgb)
    gpu.text("Aa",sample.x+53,sample.cy,45,ink,center:true)
    gpu.rect(sample.child(103,19,1,sample.h-38),colors.s_line.rgb)
    let x=sample.x+121,width=sample.right-x-12
    gpu.text("Nautica OS",x,sample.cy-24,18,ink,face:.semibold)
    gpu.text(gpu.fitted("The quick brown fox jumps over the lazy dog.",width,13),x,sample.cy+3,13,ink)
    let note=gpu.fontAvailable ? "ABCDEFGHIJKLMNOPQRSTUVWXYZ  0123456789":"Font unavailable. Using Inter."
    gpu.text(gpu.fitted(note,width,11),x,sample.cy+28,11,ink,alpha:0.85)
    for (i,field) in fields.enumerated() {
        let keys=field.choices.map(PreferenceField.text),initial=keys.firstIndex(of:PreferenceField.text(field.value))!
        let index=keys.firstIndex(of:prefs[field.key] ?? "") ?? initial
        let labels=field.key=="systemFontSize" ? keys.map{$0+" pt"}:field.names
        let row=group.child(0,169+i*49,group.w,49)
        if i>0 {gpu.rect(row.child(13,0,row.w-26,1),colors.s_line.rgb)}
        segmented(field.title,labels,index,default:initial){prefs[field.key]=keys[$0]}(row)
    }
}

func appearanceChoices(_ b:Box) {
    let group=b.child(0,0,b.w,320)
    card(group,10,tile,colors.s_line.rgb)
    let header=resetSpace(b.child(0,0,b.w,47),compactFrames){chooseTitleTheme(nil)}
    let picker=header.child(header.w-189,10,174,27)
    let fonts=Box(picker.x-139,picker.y,128,picker.h)
    smallButton(fonts,"System Font…",id:ControlID(windowScope("settings"),"font.open")){settingsPage("systemfont")}
    let label=fonts.x-b.x-20
    gpu.text(gpu.measure("Title bar theme",14,face:.semibold)<=label ? "Title bar theme":"Theme",b.x+15,b.y+23,14,ink,face:.semibold)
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
    logoGalleryButton(footer,primary:false)
    segmented("Mode",["Light","Dark"],dark ? 1:0,default:nativePrefs.inherited["dark"]=="0" ? 0:1){dark=$0==1}(footer.child(footer.w-298,0,298,footer.h))
}

private func themePreview(_ scene:Box) {
    gpu.rect(scene,dark ? 0x254361:0x93c2d6,10)
    let paper=desktopPapers[parkedDesktop("settings") ?? activeDesktop]
    gpu.wallpaperPreview(paper,scene,10)
    let left=scene.child(14,13,scene.w*60/100,170)
    let right=scene.child(scene.w*42/100,49,scene.w*58/100-14,152)
    func sample(_ b:Box,_ name:String,_ viewer:Bool)->Box {
        let bar=frameAppearance.titleBar(b,tools:2)
        let theme=titleTheme
        let corner=theme==nil ? 10:17
        titleShadow(b,corner,active:viewer)
        if let theme {
            gpu.titleMaterial(b,corner,theme)
            _=titleMarks(theme,bar,windowControls,viewer,[.close,.minimize,.enter])
        } else {
            gpu.paint(b,colors.bar,corner);gpu.standardMaterial(b,corner)
            for i in 0..<3 {gpu.light(i,viewer ? "on":dark ? "dark":"light",b.x+17+20*i,b.y+15,12)}
        }
        let color=theme==nil ? ink:frameAppearance.material.text
        gpu.text(name,bar.title.x,bar.title.cy,12,color,limit:bar.title.w,face:.bold)
        for (i,box) in bar.tools.enumerated() {symbol((viewer ? ["share","eye"]:["search","grid"])[i],box.cx,box.cy,14,color)}
        let content=theme==nil ? b.child(1,31,b.w-2,b.h-32):bar.content
        gpu.paint(content,colors.pane,theme==nil ? 8:11)
        if viewer {activeWindowStroke(b,corner)}
        return content
    }
    let files=sample(left,"Finder",false)
    for (i,item) in ["Projects","Desktop Wallpaper"].enumerated() {
        let row=files.child(6,6+i*26,files.w-12,25)
        if i==1 {gpu.rect(row,0x0867d9,5)}
        symbol(i==0 ? "folder":"pictures",row.x+14,row.cy,15,i==1 ? 0xffffff:tint)
        gpu.text(item,row.x+29,row.cy,11,i==1 ? 0xffffff:ink)
    }
    let photo=sample(right,"Quick Look",true)
    gpu.wallpaperPreview(paper,photo,titleTheme==nil ? 8:11)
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
