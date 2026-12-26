import PacificNativeKit

// These navigation fields belong to the current window. Never cache an overlay's input.
private struct Navigation {
    var offset=scroll,field=focusField,term=query,results=resultFocus,section=group
    func apply() {
        scroll=offset;focusField=field;query=term;resultFocus=results;group=section
    }
}
private var positions=[String:Navigation]()
private var finderPosition:(path:String,selection:Set<String>,lead:String)?
private var settingsPane=""

func forgetPosition(_ id:String) {
    positions[id]=nil
    if id=="files" {finderPosition=nil}
}
func restorePosition(_ id:String) {
    guard let saved=positions[id] else {return}
    if id=="files" {
        guard let f=finderPosition,f.path==folder else {return}
        selectionHome=id
        choose(f.selection,lead:f.lead)
    }
    if id=="settings" && settingsPane != pane {return}
    saved.apply()
}
func drawWithNavigation(_ id:String) {
    let front=id==page
    if front || showingOverview {
        drawWindow(id)
        if front,overlay.isEmpty,!showingOverview,["files","settings","pictures","report","activity","widgets"].contains(id) || isTerminal(id) {
            var saved=Navigation()
            if saved.field != titleSearchField(id) {saved.field="";saved.term="";saved.results=false}
            positions[id]=saved
            if id=="files" {finderPosition=(folder,fileSelection,selectedItem)}
            if id=="settings" {settingsPane=pane}
        }
    } else {
        let current=Navigation()
        (positions[id] ?? Navigation(offset:0,field:"",term:"",results:false,section:"")).apply()
        drawWindow(id)
        current.apply()
    }
}
