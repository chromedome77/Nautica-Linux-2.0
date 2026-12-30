import PacificNativeKit

private func placementKey(_ app:String)->String? {
    guard !monitorProcess,!app.isEmpty,app != "stickies",app != "about",
          apps.contains(where:{$0.id==app}),!opensOutside(app) else {return nil}
    let output=String(cString:shell_output())
    return "placement."+app+"."+(output.isEmpty ? "default":output)
}

func rememberPlacement(_ id:String,_ app:String) {
    guard !isFull(id),!isTiled(id),!expanded.contains(id),(!showingOverview || parkedDesktop(id) != nil),!on("stage"),
          let b=frames[id],let key=placementKey(app) else {return}
    let area=desktopWork
    prefs[key]=WindowPlacement(box:b,work:area,desktop:parkedDesktop(id) ?? activeDesktop).encoded
}

func recallPlacement(_ id:String) {
    guard !id.isEmpty,!stack.contains(id),!stashed.contains(id),!on("stage"),!showingOverview else {return}
    let app=appID(id)
    guard let key=placementKey(app),let data=prefs[key],let saved=WindowPlacement(data),
          !stack.contains(where:{appID($0)==app}),!stashed.contains(where:{appID($0)==app}) else {return}
    if saved.desktop<=desktopCount {switchDesktop(saved.desktop)}
    let work=desktopWork
    let size=app=="math" ? DesktopLayout.window(calculatorKind,in:work):nil
    let b=saved.rect(in:work,minimum:DesktopLayout.least(app),fixed:size)
    if size==nil {customSize[id]=b}
    placed.insert(id)
    frames[id]=b
}
func forgetPlacementDesktop(_ index:Int) {
    for (key,value) in prefs where key.hasPrefix("placement.") {
        if var entry=WindowPlacement(value),entry.desktop>=index {
            entry.desktop=max(1,entry.desktop-1)
            prefs[key]=entry.encoded
        }
    }
}
