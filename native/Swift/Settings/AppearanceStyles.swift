import PacificNativeKit

private func styleRow(_ title:String,_ value:String,preview:((Int,Int)->Void)?=nil,
                      menu:@escaping ()->[MenuItem])->PrefRow {
    {row in
        let anchor=row.inset(10)
        let over=windowTool(row,"style."+title,title+" "+value){
            titlePopup(anchor,menu(),trailing:true)
        }
        if over {gpu.rect(row.inset(2),ink,8,0.06)}
        let edge=row.right-39
        let text=gpu.fitted(value,row.w/2,13,face:.medium)
        let x=edge-gpu.measure(text,13,face:.medium)
        gpu.controlLabel(title,row,13,ink,x:row.x+16,face:.regular)
        preview?(x-19,row.cy)
        gpu.controlLabel(text,row,13,ink,x:x)
        symbol("down",row.right-20,row.cy,13,over ? tint:muted)
    }
}

func appearanceStyles()->[PrefRow] {
    func preference(_ title:String,_ key:String)->PrefRow {
        guard let field=nativePrefs.book.fields[key] else {return readout(title,"Unavailable")}
        let initial=PreferenceField.text(field.value)
        let selected=prefs[key] ?? initial
        let preview:((Int,Int)->Void)?=key=="pointerStyle" ? {x,y in gpu.icon("pointer-"+selected,x,y,23)}:nil
        return styleRow(title,selected,preview:preview) {
            field.names.map {name in
                var item=MenuItem(name,name==initial ? "Default":"",checked:name==selected){prefs[key]=name}
                if key=="pointerStyle" {item.icon="pointer-"+name}
                return item
            }
        }
    }
    let basis=DockIconSet(savedIcons)
    let icons=styleRow("Icons",basis.name,preview:{x,y in
        gpu.face(gpu.iconFace(.finder,savedIcons),x,y,22,dark:dark)
    }){
        DockIconSet.choices.map {choice in
            MenuItem(choice.name,choice.letters == .deep ? "Default":"",checked:choice.name==basis.name){
                applyDockIconSet(choice)
            }
        }
    }
    let windows=styleRow("Title bars",titleTheme?.name ?? "Standard"){
        let choices:[TitleBarTheme?]=[nil]+TitleBarTheme.catalog
        return choices.map{theme in
            MenuItem(theme?.name ?? "Standard",theme==nil ? "Default":"",checked:theme?.id==titleTheme?.id){chooseTitleTheme(theme?.id)}
        }
    }
    let dock=styleRow("Dock",dockDesign.look.rawValue){
        DockLook.allCases.map {look in
            MenuItem(look.rawValue,look == .match ? "Default":"",checked:look==dockDesign.look){dockDesign.look=look}
        }
    }
    return [preference("Cursor","pointerStyle"),icons,windows,dock,preference("Widgets","widgetTheme"),preference("Spotlight","spotlightTheme")]
}

let wallpaperRow:PrefRow={row in
    let paper=desktopPapers[parkedDesktop("settings") ?? activeDesktop]
    let name=wallpaperName(paper)
    let over=windowTool(row,"background.wallpaper","Wallpaper "+name){settingsPage("wallpaper")}
    if over {gpu.rect(row.inset(2),ink,8,0.06)}
    let text=gpu.fitted(name,row.w/2,13,face:.medium)
    let x=row.right-39-gpu.measure(text,13,face:.medium)
    gpu.controlLabel("Wallpaper",row,13,ink,x:row.x+16,face:.regular)
    gpu.wallpaperPreview(paper,Box(x-55,row.cy-14,45,28),5)
    gpu.controlLabel(text,row,13,ink,x:x)
    symbol("forward",row.right-20,row.cy,13,over ? tint:muted)
}
