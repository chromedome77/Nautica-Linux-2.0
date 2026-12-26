import PacificNativeKit

/// Finder has any number of windows, "files" and "files-2" and so on. The globals of Finder (tabs, view, selection, places on the
/// screen) belong to one of them, the one used last. The others wait here, and are put in place while they are drawn or asked.
private(set) var finderID="files"
private var waiting=[String:FinderState]()
func isFinder(_ id:String)->Bool {id=="files" || id.hasPrefix("files-")}

struct FinderState {
    var tabs=PacificNative.tabs,view=finderView,expandedFolders=PacificNative.expandedFolders,depth=listDepth,sideOffset=PacificNative.sideOffset
    var selection=fileSelection,lead=selectedItem,anchor=selectionAnchor
    var scroll=PacificNative.scroll,query=PacificNative.query,field=focusField,results=resultFocus
    var keys=shownKeys,columns=fileColumns,spot=finderSpot,pitch=finderPitch,offset=finderOffset,body=finderBody,side=sidebarPlaces
    func apply() {
        PacificNative.tabs=tabs;finderView=view;PacificNative.expandedFolders=expandedFolders;listDepth=depth;PacificNative.sideOffset=sideOffset
        selectedItem=lead;restoreSelection(selection,anchor)
        PacificNative.scroll=scroll;PacificNative.query=query;focusField=field;resultFocus=results
        shownKeys=keys;fileColumns=columns;finderSpot=spot;finderPitch=pitch;finderOffset=offset;finderBody=body;sidebarPlaces=side
    }
    /// A window in the background has no search field in use, and nothing chosen when the choice was made elsewhere.
    mutating func rest(_ mine:Bool) {
        query="";field="";results=false
        if !mine {selection=[];lead="";anchor=""}
    }
}
/// Looks at Finder's globals as those of this window.
func asFinder<T>(_ id:String,_ act:()->T)->T {
    guard id != finderID,let other=waiting[id] else {return act()}
    let mine=FinderState(),home=finderID
    other.apply();finderID=id
    let result=act()
    waiting[id]=FinderState();mine.apply();finderID=home
    return result
}
/// This window is the one in use from now on.
func showFinder(_ id:String) {
    guard id != finderID,let next=waiting.removeValue(forKey:id) else {return}
    var old=FinderState()
    old.rest(selectionHome==finderID)
    waiting[finderID]=old
    next.apply();finderID=id;selectionHome=id
    leaveMissingFolder()
}
func finderClosed(_ id:String) {
    waiting[id]=nil
    guard id==finderID else {return}
    if let next=(stashed+stack).last(where:{isFinder($0) && $0 != id && waiting[$0] != nil}) {showFinder(next);waiting[id]=nil}
}
func finderFolder(_ id:String)->String {id==finderID ? folder:waiting[id]?.tabs.current.location ?? "home"}
func keptScroll(_ id:String)->Int? {waiting[id]?.scroll}
func newFinderWindow(_ place:String="home") {
    let open=(stack+stashed).filter(isFinder)
    guard !open.isEmpty else {overlay="";tabs=FolderTabs();tabs.visit(place);openPage(finderID);return}
    guard open.count<16 else {complain("Close a Finder window before opening another one.");return}
    let id=(["files"]+(2...17).map{"files-\($0)"}).first{!open.contains($0)}!
    let work=DesktopLayout.workArea(full,dock:dockSize,hidden:autoHide),usual=DesktopLayout.window("files",in:work),old=frames[finderID] ?? usual
    clearInput()
    var next=FinderState()
    next.rest(false)
    next.tabs=FolderTabs();next.tabs.visit(place);next.expandedFolders=[];next.scroll=0;next.sideOffset=0
    waiting[id]=next
    // A little lower to the right, and at the top left again where there is no more room.
    var box=Box(old.x+22,old.y+22,old.w,old.h)
    if box.right>work.right || box.bottom>work.bottom {box=Box(work.x+22+(open.count*22)%88,work.y+22,old.w,old.h)}
    frames[id]=DesktopLayout.constrained(box,to:work);customSize[id]=frames[id];placed.insert(id)
    openPage(id)
}
