import PacificNativeKit

/// Go and View use the same action, availability and key in the menu and at the keyboard.
struct FinderCommand {
    let item:MenuItem
    let symbol:Int32,modifiers:Int32
    init(_ title:String,_ key:Unicode.Scalar,shift:Bool=false,option:Bool=false,enabled:Bool=true,_ action:@escaping ()->Void) {
        symbol=key=="↑" ? 0xff52:Int32(key.value)
        modifiers=(shift ? 1:0) | (option ? 2:0)
        let hint=(option ? "⌥":"")+(shift ? "⇧":"")+"⌘"+String(key).uppercased()
        item=MenuItem(title,hint,enabled:enabled,action:action)
    }
    init(_ item:MenuItem) {self.item=item;symbol=0;modifiers=0}
}
var finderGo:[FinderCommand] {
    let parent=ancestors().dropLast().last ?? "Computer"
    return [
        .init("Back","[",enabled:isFinder(page) && !tabs.current.backward.isEmpty){folderStep(-1)},
        .init("Forward","]",enabled:isFinder(page) && !tabs.current.forward.isEmpty){folderStep(1)},
        .init("Enclosing Folder","↑",enabled:isFinder(page) && folder != "Computer"){navigate(parent)},
        .init(.divider),
        .init("Recents","f",shift:true){navigate("Recents")},
        .init("Documents","o",shift:true){navigate("Documents")},
        .init("Desktop","d",shift:true){navigate("Desktop")},
        .init("Downloads","l",option:true){navigate("Downloads")},
        .init("Home","h",shift:true){navigate("home")},
        .init(MenuItem("Pictures"){navigate("Pictures")}),
        .init("Computer","c",shift:true){navigate("Computer")},
        .init("Network","k",shift:true){openSide("Network")},
        .init("AirDrop","r",shift:true){openSide("AirDrop")},
        .init("Applications","a",shift:true){navigate("Applications")},
        .init("Utilities","u",shift:true){navigate(utilityFolder)},
        .init(MenuItem("Dev Utils"){navigate(developerFolder)}),
        .init(MenuItem("Non-Native Apps"){navigate(outsideFolder)}),
        .init(.divider),
        .init("Go to Folder…","g",shift:true,folderPrompt),
        .init("Connect to Server…","k",serverDialog),
        .init(.divider),.init(MenuItem("Linux Desktop…"){openGnome()})
    ]
}
var finderBars:[FinderCommand] {
    let active=isFinder(page)
    return [
        .init(on("hidePathBar") ? "Show Path Bar":"Hide Path Bar","p",option:true,enabled:active){toggle("hidePathBar")},
        .init(on("hideStatusBar") ? "Show Status Bar":"Hide Status Bar","/",enabled:active){toggle("hideStatusBar")},
        .init(showPreview ? "Hide Preview":"Show Preview","p",shift:true,enabled:active && [.icons,.list].contains(finderView)){showPreview.toggle()}
    ]
}

var finderTabItems:[MenuItem] {
    let count=tabs.tabs.count
    return [MenuItem("Show Previous Tab","⌃⇧Tab",enabled:count>1){tabs.select((tabs.index+count-1)%count);openPage(finderID)},
            MenuItem("Show Next Tab","⌃Tab",enabled:count>1){tabs.select((tabs.index+1)%count);openPage(finderID)}]
}

func saveFinderSearch() {
    guard focusField=="files",!query.isEmpty else {return}
    if query.contains("|") {complain("Choose a search without a vertical bar.");return}
    if !favorites.has("Search "+query) {favorites.place(["Search "+query])}
    navigate("Search "+query)
}
func findInFinder() {
    if !isFinder(page) {openPage(finderID)}
    focusField="files";query="";scroll=0;dirty()
}
func finderCommand(_ key:Int32)->Bool {
    let held=terminal_modifiers()
    guard !asking,held&12==4 || held&12==8 else {return false}
    if held==4 && key==103 {folderPrompt();return true} // Ctrl+G
    if held&3==0 && key==102 {findInFinder();return true}
    let item:MenuItem
    if held&14==4 && (key==0xff09 || key==0xfe20) && isFinder(page) {
        item=finderTabItems[held&1==1 || key==0xfe20 ? 0:1]
    } else {
        guard key != 0,let entry=(finderGo+finderBars).first(where:{$0.symbol==key && $0.modifiers==held&3}) else {return false}
        item=entry.item
    }
    if item.enabled {item.action();dirty()}
    return true
}
