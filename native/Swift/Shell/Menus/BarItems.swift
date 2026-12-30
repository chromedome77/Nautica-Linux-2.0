import PacificNativeKit

struct BarStyle {
    var preview=false,settings=prefs,background=barBackground
    private func number(_ name:String,_ fallback:Int)->Int {settings[name].flatMap(Int.init) ?? fallback}
    private var light:Bool {gpu.lightTop}
    private var backdrop:Int {light ? 0xc4c4c4:0x333333}
    static let bases=["Auto","Black","White"]
    var base:Int {min(2,max(0,number("bar.base",0)))}
    var opacity:Int {min(100,max(0,number("bar.opacity",base==0 ? 15:100)))}
    private var defaultBlur:Int {base==0 && opacity>0 ? 24:0}
    private var blur:Int {min(40,max(0,number("bar.blur",defaultBlur)))}
    var strength:Int {min(100,max(0,number("bar.strength",0)))}
    var color:Int {Int(settings["bar.color"] ?? "",radix:16).map{$0 & 0xffffff} ?? tint}
    private var plain:Int {base==0 ? (light ? 0xffffff:0):base==1 ? 0:0xffffff}
    private var rgb:Int {blend(plain,color,Double(strength)/100)}
    private var alpha:Float {!background ? 0:on("reduceTransparency") ? 1:Float(opacity)/100}
    var foreground:Int {
        return MenuColors.luminance(blend(backdrop,rgb,Double(alpha)))>0.179 ? 0x17171b:0xffffff
    }
    func paint(_ area:Box) {
        let radius=preview ? 7:0
        let amount=background && alpha<1 && on("liveBlur") ? blur:0
        if preview {gpu.menuBarBackdrop(area,radius,amount)}
        guard background else {return}
        if !preview && amount>0 {
            gpu.acrylic(area,radius,rgb,alpha,blur:amount)
        } else if alpha>0 {
            gpu.rect(area,rgb,radius,alpha)
        }
        if !preview && alpha>0 {gpu.rect(area.child(0,area.h-1,area.w,1),0,0,0.12)}
    }
    var backgroundRows:[PrefRow] {
        let visible=prefSwitch("Show menu bar background",background,default:nativePrefs.inherited["bar_background"] != "0"){barBackground.toggle()}
        let transparency=prefScale("Transparency",100-opacity,0,100,"%"){
            prefs["bar.opacity"]=String(100-$0);barBackground=true
        }
        let softness=prefScale("Blur",blur,0,40," pt"){
            prefs["bar.blur"]=String($0);barBackground=true
        }
        var rows=[visible,resettable(transparency,settings["bar.opacity"] != nil){prefs["bar.opacity"]=nil},
                  resettable(softness,settings["bar.blur"] != nil){prefs["bar.blur"]=nil}]
        if background && opacity<100 && on("reduceTransparency") {
            rows.append(prefAction("Reduce transparency keeps the menu bar solid","Accessibility…"){settingsPage("accessibility")})
        }
        return rows
    }
    var colorRows:[PrefRow] {
        let baseRow=segmented("Base color",Self.bases,base,default:0){i in
            prefs["bar.base"]=String(i);barBackground=true
        }
        let tintRow:PrefRow={row in
            let r=resetSpace(row,prefs["bar.color"] != nil){prefs["bar.color"]=nil}
            gpu.text("Tint color",r.x+13,r.cy,13,ink)
            let swatch=Box(r.right-142,r.cy-10,38,20)
            gpu.rect(swatch,color,6);gpu.outline(swatch,6,ink,0.26)
            button(swatch){chooseBarTint(color)}
            smallButton(Box(r.right-94,r.cy-13,81,26),"Choose…"){chooseBarTint(color)}
        }
        return [baseRow,tintRow,
            resettable(prefScale("Tint strength",strength,0,100,"%"){prefs["bar.strength"]=String($0);barBackground=true},strength != 0){prefs["bar.strength"]=nil}]
    }
}

private let appLabels=["File","Edit","View","Go","Format","Font","Color","Photo","Shell","Window","Help"]
var appMenuLayout:TitleToolOrder {TitleToolOrder(appLabels,saved:prefs["bar.menus"])}
var barItemLayout:TitleToolOrder {statusOrder(prefs["bar.items"])}
private let centerItems:[Widget]=[.stage,.display,.media]
private func statusOrder(_ saved:String?=nil)->TitleToolOrder {
    let modules=(optionalModules+utilityModules+centerItems).filter(offered).map{ $0.rawValue }
    return TitleToolOrder(extensionBarNames+[statsTitle,"Desktops"]+modules+barOrder+["Control Center","Clock"],saved:saved)
}
func iconKey(_ name:String)->String {"bar.icon."+name}
func barPicture(_ name:String,_ box:Box,_ color:Int=barInk)->Bool {
    drawBarIcon(prefs[iconKey(name)],box,color)
}
func barWidget(_ name:String)->Widget? {(utilityModules+optionalModules+centerItems).first{$0.rawValue==name}}
func statusOn(_ name:String)->Bool {
    if name==statsTitle {return on("bar.stats")}
    if let widget=barWidget(name) {return visibleModules.contains(widget)}
    if barOrder.contains(name) {return !hidden.contains(name)}
    return true
}
func statusItems(_ settings:[String:String]=prefs,modules:Set<Widget>=visibleModules,excluding:Set<String>=hidden)->[String] {
    statusOrder(settings["bar.items"]).visible.filter{name in
        if name==statsTitle {return settings["bar.stats"]=="1"}
        if onlyWhenActive(name,settings) && !controlIsActive(name) {return false}
        if let widget=barWidget(name) {return modules.contains(widget) && offered(widget)}
        return !excluding.contains(name)
    }
}
func barLabels(_ standard:[String],_ settings:[String:String])->[String] {
    guard let saved=settings["bar.menus"] else {return standard}
    return [standard[0]]+TitleToolOrder(appLabels,saved:saved).visible.filter{standard.dropFirst().contains($0)}
}
func menuWidth(_ label:String,_ first:Bool,_ settings:[String:String])->Int {
    if !first && hasBarIcon(settings[iconKey(label)]) {return BarSpacing.pitch(settings)}
    return max(24,gpu.measure(label,13,face:first ? .bold:.medium)+2*BarSpacing.padding(settings))
}
func statusIcon(_ name:String,_ b:Box,_ color:Int,_ settings:[String:String]=prefs) {
    if drawBarIcon(settings[iconKey(name)],b,color) {return}
    if name=="Desktops" {symbol("desktops",b.cx,b.cy,24,color)}
    else if name==statsTitle {symbol("pax-chart",b.cx,b.cy,17,color)}
    else if name=="Clock" {gpu.icon(Widget.clock.symbol,b.cx,b.cy,17,color)}
    else if let widget=barWidget(name) {gpu.icon(widget.symbol,b.cx,b.cy,17,color)}
    else if name.hasPrefix("extension:") {gpu.text("···",b.cx,b.cy,14,color,center:true)}
    else {symbol(statusSymbol(name),b.cx,b.cy,18,color)}
}
func barContextMenu()->[MenuItem] {
    func settings() {settingsPage("menubar");scroll=0}
    func spacing(_ key:String,_ value:Int,_ compact:Int,_ standard:Int,_ wide:Int)->[MenuItem] {
        let choices=[("Compact",compact),("Default",standard),("Wide",wide)]
        let custom = !choices.contains{$0.1==value}
        return choices.map { label,points in
            MenuItem(label,"\(points) pt",checked:value==points){
                prefs[key]=points==standard ? nil:String(points)
            }
        } + [.divider,MenuItem("Custom…",custom ? "\(value) pt":"",checked:custom,action:settings)]
    }
    let icons=spacing("bar.pitch",BarSpacing.pitch(prefs),26,BarSpacing.pitch([:]),44)
    let labels=spacing("bar.padding",BarSpacing.padding(prefs),6,BarSpacing.padding([:]),16)
    let extensions=extensionVisibilityItems()
    var rows:[MenuItem]=[
        MenuItem("Customize Menu Bar…",action:editBar),
        MenuItem("Add or Remove Extensions…",action:manageExtensions),.divider,
        MenuItem("Icon Spacing",children:icons),MenuItem("Menu Padding",children:labels),
        MenuItem("Show Background",checked:barBackground){barBackground.toggle()},
        MenuItem("Show Menu Bar Stats",checked:on("bar.stats"),action:toggleMenuStats)]
    if !extensions.isEmpty {rows += [.divider]+extensions}
    return rows+[.divider,MenuItem("Menu Bar Settings…",action:settings)]
}

func toggleBarVisibility(_ name:String,menus:Bool=false) {
    var layout=menus ? appMenuLayout:barItemLayout
    guard layout.names.contains(name) else {return}
    if layout.hidden.contains(name) {layout.hidden.remove(name)} else {layout.hidden.insert(name)}
    prefs[menus ? "bar.menus":"bar.items"]=layout.saved
}

private var editingMenus=false,itemOffset=0
func editBar() {
    editingMenus=false;itemOffset=0;popup("barEditor")
}
func scrollBarEditor(_ by:Int) {itemOffset=max(0,itemOffset+by);dirty()}
func barEditor() {
    let w=min(558,width-26),h=min(580,height-62),b=Box((width-w)/2,(height-h+26)/2,w,h)
    gpu.rect(full,0,0,0.22);sheet(b);button(b){}
    gpu.text("Customize Menu Bar",b.x+21,b.y+26,16,ink,face:.bold)
    segmented("",["Status Items","App Menus"],editingMenus ? 1:0){editingMenus=$0==1;itemOffset=0}(b.child(0,5,w-5,42))
    gpu.text("Choose symbols or PNGs, reorder items, or turn them off.",b.x+21,b.y+57,13,muted)
    var layout=editingMenus ? appMenuLayout:barItemLayout
    let names=layout.names,key=editingMenus ? "bar.menus":"bar.items"
    let rows=max(1,(h-146)/41)
    itemOffset=min(itemOffset,max(0,names.count-rows))
    let area=b.child(15,77,w-30,rows*41)
    gpu.paint(area,colors.pane,9)
    for (i,name) in names.enumerated() where (itemOffset..<itemOffset+rows).contains(i) {
        let r=area.child(0,(i-itemOffset)*41,area.w,41)
        if i>itemOffset {gpu.rect(r.child(10,0,r.w-20,1),stroke)}
        let enabled=statusOn(name) && !layout.hidden.contains(name)
        let check=r.child(12,12,17,17)
        gpu.rect(check,enabled ? 0x0867d9:colors.field.rgb,5)
        if enabled {symbol("check",check.cx,check.cy,13,0xffffff)} else {gpu.outline(check,5,muted)}
        button(check.inset(-6)){
            if name==statsTitle {toggleMenuStats()}
            else if let widget=barWidget(name) {
                if enabled {visibleModules.remove(widget)} else {visibleModules.insert(widget)}
            } else if barOrder.contains(name) {
                if enabled {hidden.insert(name)} else {hidden.remove(name)}
            } else {toggleBarVisibility(name,menus:editingMenus)}
        }
        let icon=r.child(37,4,33,33)
        if !editingMenus {statusIcon(name,icon,ink)} else if !barPicture(name,icon,ink) {gpu.text("Aa",icon.cx,icon.cy,12,muted,center:true)}
        button(icon){pickBarIcon(iconKey(name),extensionBarTitle(name) ?? name)}
        let label=extensionBarTitle(name) ?? (name=="Network" ? "Wi-Fi":name=="Search" ? "Spotlight":name)
        gpu.text(gpu.fitted(label,r.w-315,13),r.x+73,r.cy,13,enabled ? ink:muted)
        smallButton(r.child(r.w-231,8,80,25),"Choose…"){pickBarIcon(iconKey(name),extensionBarTitle(name) ?? name)}
        smallButton(r.child(r.w-145,8,60,25),"Reset",enabled:prefs[iconKey(name)] != nil){prefs[iconKey(name)]=nil}
        for (j,by) in [-1,1].enumerated() {
            let to=i+by
            smallButton(r.child(r.w-77+j*34,8,29,25),j==0 ? "↑":"↓",enabled:names.indices.contains(to)){
                layout.move(name,to:to);prefs[key]=layout.saved
                itemOffset=max(0,min(to,max(itemOffset,to-rows+1)))
            }
        }
    }
    smallButton(b.child(17,h-47,115,27),"Reset Order"){layout.names=(editingMenus ? TitleToolOrder(appLabels,saved:nil):statusOrder()).names;prefs[key]=layout.saved;itemOffset=0}
    smallButton(b.child(153,h-47,31,27),"‹",enabled:itemOffset>0){scrollBarEditor(-rows)}
    gpu.text("\(itemOffset+1)–\(min(itemOffset+rows,names.count)) of \(names.count)",b.x+239,b.bottom-33,12,muted,center:true)
    smallButton(b.child(292,h-47,31,27),"›",enabled:itemOffset+rows<names.count){scrollBarEditor(rows)}
    smallButton(b.child(w-104,h-47,87,27),"Done",primary:true){overlay=""}
}
