import PacificNativeKit
import Glibc

// These window-local allocations were captured from the running Hybrid apps via AT-SPI.
// The reference excludes the 96 px left and 82 px upper decoration margins.
var actual=[String:Box]()
func recordWindow(_ id:String) -> Box {
    let screen=Box(0,0,1440,900)
    let work=DesktopLayout.workArea(screen,dock:52,hidden:false)
    let f=DesktopLayout.window(id,in:work)
    let r=Box(0,0,f.w,f.h)
    actual[id]=r
    for i in 0..<3 {actual[id+".light\(i)"]=DesktopLayout.light(r,id,i)}
    return r
}
actual["textedit.body"]=DesktopLayout.editorBody(recordWindow("textedit"))
let settings=SettingsLayout(recordWindow("settings"))
let compact=SettingsLayout(Box(0,0,850,475))
precondition(compact.row(11,scroll:compact.reveal(11,offset:0)).bottom==compact.list.bottom)
precondition(compact.reveal(0,offset:300)==74)
precondition(settings.reveal(11,offset:0)==0)
let gallery=GalleryLayout(settings.content)
actual["settings.search"]=settings.search
actual["settings.account"]=settings.account
actual["settings.back"]=settings.navigation(0)
actual["settings.forward"]=settings.navigation(1)
actual["settings.choose"]=gallery.choose
actual["settings.collection"]=gallery.collection
actual["settings.filter"]=gallery.search
actual["settings.title"]=gallery.title
actual["settings.preview"]=gallery.preview
for i in 0..<9 {actual["settings.cell\(i)"]=gallery.grid.cell(i)}
let calc=recordWindow("math")
for i in 0..<20 {actual["math.key\(i)"]=DesktopLayout.key(calc,i)}
let finder=FinderLayout(recordWindow("files"))
for i in 0..<15 {actual["files.row\(i)"]=finder.row(i)}
for i in 0..<8 {actual["files.cell\(i)"]=finder.grid(64).cell(i)}
for (i,name) in ["Favorites","Locations","Tags"].enumerated() {actual["files."+name]=finder.section(i)}
for i in 0..<7 {
    actual["files.strip\(i)"]=finder.strip.cell(i)
    actual["files.list\(i)"]=finder.nameCell(i,columns:false)
    actual["files.column\(i)"]=finder.nameCell(i,columns:true)
}
actual["files.galleryImage"]=finder.galleryImage
actual["files.galleryTitle"]=finder.galleryTitle
actual["files.galleryKind"]=finder.galleryKind
actual["files.Search"]=finder.search
actual["files.Icon Size"]=finder.sizeSlider
let pictures=PicturesLayout(recordWindow("pictures"))
for i in 0..<4 {actual["pictures.row\(i)"]=pictures.row(i)}
let about=AboutLayout(recordWindow("about"))
actual["about.Pacific OS"]=about.title
actual["about.System details"]=about.details
for (i,name) in ["Processor","Graphics","Memory","Operating system","Display"].enumerated() {
    actual["about."+name]=about.key(i)
}
let count=actual.count
let file=fopen(CommandLine.arguments[1],"r")!
var line=[CChar](repeating:0,count:512)
var errors=0
while fgets(&line,512,file) != nil {
    let fields=String(cString:line).dropLast().split(separator:"\t")
    let id=String(fields[0])
    let a=fields.dropFirst().map{Int($0)!}
    let expected=Box(a[0],a[1],a[2],a[3])
    let value=actual.removeValue(forKey:id)
    if expected != value {print(id,expected,"vs",value as Any); errors+=1}
}
fclose(file)
precondition(actual.isEmpty && errors==0,"Hybrid geometry changed")
// Test the gap distribution at widths that leave one or more remainder pixels.
for w in 300...2560 {
    let flow=Flow(Box(0,0,w,640),minimum:156,rowHeight:128,gap:10,spacing:12)
    precondition(flow.cell(flow.columns-1).right==w)
    for i in 1..<flow.columns {precondition(flow.cell(i).x==flow.cell(i-1).right+10)}
}
print("Matched all \(count) Hybrid allocations. Checked 2261 grid widths.")
