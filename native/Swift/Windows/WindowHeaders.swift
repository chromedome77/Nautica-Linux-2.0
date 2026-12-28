import PacificNativeKit

extension TitleTool {
    static func viewMode(_ i:Int)->TitleTool {
        TitleTool("pk-"+["grid","list","columns","gallery"][i],["Icons","List","Columns","Gallery"][i],
                  selected:finderView.rawValue==i,pressable:true){_ in setView(i)}
    }
    static func find(_ document:Editor?)->TitleTool {
        let shown=document?.findBar?.shown==true
        return TitleTool("pk-search","Find",enabled:document != nil,selected:shown,pressable:!shown){_ in document?.search("Find…")}
    }
}

func windowHeader(_ id:String)->WindowHeader {
    let name=windowTitle(id)
    func popupTool(_ symbol:String,_ label:String,_ menu:String)->TitleTool {
        TitleTool("pk-"+symbol,label){box in popup(menu,box.x,box.bottom+3)}
    }
    let side=TitleTool("pk-sidebar","Sidebar"){_ in toggleSide(id)}
    let search=TitleTool("pk-search","Search"){_ in
        if id=="settings" {findSettings();return}
        focusField=titleSearchField(id) ?? "";query=id=="activity" ? activitySearch:"";scroll=0
    }
    switch appID(id) {
    case "files":
        let views=(0..<4).map(TitleTool.viewMode)
        return WindowHeader(title:name,tools:[
            side,TitleTool("pk-back","Back",enabled:!tabs.current.backward.isEmpty){_ in folderStep(-1)},
            TitleTool("pk-forward","Forward",enabled:!tabs.current.forward.isEmpty){_ in folderStep(1)}
            ]+views+[
            TitleTool("pk-fine-look-share","Share",enabled:!fileSelection.isEmpty){runTool("Share",$0)},
            TitleTool("pk-ellipsis","More"){runTool("Action",$0)},search])
    case "settings":
        var tools=[side,TitleTool("pk-back","Back",enabled:viewingAppPermissions || reviewingPackage || !paneHistory.isEmpty){_ in stepSettings(0)},
                   TitleTool("pk-forward","Forward",enabled:!paneForward.isEmpty){_ in stepSettings(1)},search]
        if let ask=paneAskTool {tools.insert(ask,at:0)}
        return WindowHeader(title:pane=="docktheme" ? "Dock Theme":panes.first{$0.first==pane}?[1] ?? "Settings",tools:tools)
    case "textedit":
        let title=(editors[id]?.modified==true ? "• ":"")+name
        return WindowHeader(title:title,tools:[
            TitleTool("pk-sidebar","Drafts",selected:editors[id]?.drawer.visible==true){_ in editors[id]?.drawer.toggle()},
            .find(editors[id]),
            popupTool("controls","Format","Format"),
            TitleTool("pk-fine-look-share","Share"){box in titlePopup(box,[
                MenuItem("Email…"){shareText(editor.title,String(editor.buffer.chars))},.divider,
                MenuItem("Copy Text"){pasteboard=String(editor.buffer.chars)},
                MenuItem("Copy Path",enabled:!editor.path.isEmpty){pasteboard=editor.path}])},
            popupTool("ellipsis","More","editorOptions")],action:("Save",{saveEditor()}))
    case "terminal":
        return WindowHeader(title:name,tools:[search,TitleTool("pk-ellipsis","More"){titlePopup($0,terminalViewMenu()+[.divider]+terminalMenu())},
                                              TitleTool("pk-plus","New Window"){_ in newTerminal()}])
    case "math":return calculatorHeader()
    case "activity":return activityHeader(search)
    case "assistant":return assistantHeader()
    case "weather":return WindowHeader(title:name,tools:[TitleTool("pk-fine-refresh","Switch units"){_ in weatherCelsius.toggle()}])
    case "player":return playerHeader()
    case "pictures":
        let title=album.isEmpty ? "Pictures":album
        return WindowHeader(title:title,tools:[side]+pictureTools(),action:pickedPhoto.map{idx in ("Set as Wallpaper",{choosePaper(idx)})})
    case "stickies":return WindowHeader(title:name,tools:[TitleTool("pk-down","Collapse"){_ in stickies[id]?.collapse()}])
    default:return WindowHeader(title:name)
    }
}

func titleSearchField(_ id:String)->String? {
    switch appID(id) {
    case "files","activity":return appID(id)
    case "terminal":return "terminalFind"
    case "settings":return "panes"
    default:return nil
    }
}

/// Layouts that own a toolbar address its original origin. Only the client below it remains visible.
func clientWindow(_ id:String,_ b:Box)->Box {
    guard compactFrames,id != "preview" else {return b}
    let body=DiminutiveTitleBar.content(b,tiled:isTiled(id))
    let header:Int
    switch appID(id) {
    case "files":header=56
    case "settings","pictures":header=52
    case "about","assistant","aibrief","aifigure","github":header=44
    case "textedit","terminal":header=Metric.titleHeight
    case "care","recorder","player":header=50
    case "weather":header=40
    default:header=0
    }
    let side=sideHidden(id) ? (isFinder(id) ? finderWidth:DesktopLayout.sidebar(id)):0
    return body.child(-side,-header,body.w+side,body.h+header)
}
