// What the whole desktop shares: the open windows, the pointer, the focus and the colors in use.
import PacificNativeKit
import FoundationEssentials
import Glibc

let gpu=Renderer()
let launcher=App("launcher","Applications","launcher")
let exitItem=App("exit","Exit session","about")
var apps=[App](), docs=[String](), artwork=[(title:String,group:String)](), panes=[[String]]()
var prefs=[String:String](), desktopFolders=[String](), hidden=Set<String>()
var pins=["files","launcher","terminal","pictures","math"]
var barOrder=["Screenshot","Focus","Bluetooth","Sound","Network","Search"]
var width=1280, height=720, pointerX = -1, pointerY = -1
var dark=true, pending:App?
var page="" {didSet {if oldValue != page {leaveTitleControls();leaveControls()}}}
var scroll=0, maxScroll=0
var placed=Set<String>()
var customSize=[String:Box]()
/// A resize in progress: the window, the edges it moves, its frame and the pointer when it began.
var resizing:(id:String,edges:WindowEdges,start:Box,x:Int,y:Int)?
var message="", cursor = -1, menuX=8, menuY=30, menuTrailing=false
// Replacing the scene drops its whole chain. A subordinate panel only covers its owner.
var overlayLayers=[String]()
var overlay:String {
    get {overlayLayers.last ?? ""}
    set {
        let old=overlay
        if old==newValue {return}
        if old=="overview" {clearOverviewPress()}
        switch (old,newValue) {
        case ("quick","info"),("quick","titleActions"),("info","tags"),("routerSetup","titleActions"):overlayLayers.append(newValue)
        default:overlayLayers=newValue.isEmpty ? []:[newValue]
        }
    }
}
func dismissOverlay() {
    if overlayLayers.count>1 {overlayLayers.removeLast()} else {overlay=""}
    dirty()
}
var stack=[String](), stashed=[String](), frames=[String:Box](), expanded=Set<String>()
var drawing="", hits=[Hit](), drag:(id:String,x:Int,y:Int)?
var slide:((Int)->Void)?
/// In a search in Finder, the keys belong to the results after a click on one, and to the text again after typing.
var resultFocus=false
var query="" {didSet{resultFocus=false}}
var focusField="" {didSet{resultFocus=false}}
var searchTyping:Bool {!focusField.isEmpty && !resultFocus}
var lastClick=0.0, history=[String]()
var pane="general", group="", paneHistory=[String]()
var dockSize=52, magnify=true, autoHide=false, barBackground=true
var dockShown=1.0
var dockBox=Box(0,0,0,0), showDock=true
var colors:Palette { Palette(dark:dark,tone:chatWindows.contains(drawing) ? ChatTheme.current.tone:nil) }
var ink:Int { colors.text.rgb }
var muted:Int { colors.secondaryText(contrast:on("contrast")).rgb }
var panel:Int { colors.window.rgb }
var tile:Int { drawing=="settings" ? colors.card.rgb:colors.s_group.rgb }
var stroke:Int { colors.line.rgb }
var tint:Int { colors.accent(prefs["accent"] ?? "blue") }
var hover:Int { dark ? 0x393b46 : 0xe6e8f0 }
var barInk:Int {noteProcess ? (dark ? 0xffffff:0x171717):BarStyle().foreground}
var user:String { prefs["name"] ?? "Home" }
var full:Box { Box(0,0,width,height) }
/// Whole rows of the launcher that fit under its search field.
var launchRows:Int { max(1,(height-145)/141) }
var launchColumns:Int { min(preferenceNumber("launcherColumns"),max(3,(width-160)/170)) }
