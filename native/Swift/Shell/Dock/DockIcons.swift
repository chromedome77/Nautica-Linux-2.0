import PacificNativeKit

struct DockIconSet:Equatable {
    let pack:IconPack?,letters:LetterSet?
    init(_ icons:IconSelection) {pack=icons.pack;letters=icons.letters}
    private init(pack:IconPack?=nil,letters:LetterSet?=nil) {self.pack=pack;self.letters=letters}
    var name:String {letters?.rawValue ?? pack?.title ?? "System"}
    static let choices=[Self()]+IconPack.allCases.map{Self(pack:$0)}+LetterSet.allCases.map{Self(letters:$0)}
    func applying(to original:IconSelection)->IconSelection {
        var icons=original
        if letters==nil {icons.pack=pack}
        icons.letters=letters
        return icons
    }
}

func dockIconChoices(_ r:Box,_ basis:DockIconSet,_ select:@escaping (DockIconSet)->Void) {
    let gap=8,columns=r.w>=500 ? 5:4
    let count=(DockIconSet.choices.count+columns-1)/columns
    let h=min(90,(r.h-48)/count-gap)
    for (i,choice) in DockIconSet.choices.enumerated() {
        let col=i%columns,x=(r.w+gap)*col/columns
        let width=(r.w+gap)*(col+1)/columns-x-gap
        let cell=r.child(x,i/columns*(h+gap),width,h)
        let active=choice.letters != nil ? choice.letters==basis.letters:basis==choice
        let over=button(cell){select(choice)}
        card(cell,9,tile,active ? tint:stroke)
        if active || over {gpu.rect(cell,tint,9,active ? 0.14:0.07)}
        if active {gpu.outline(cell.inset(1),8,tint,0.9)}
        let sample=choice.applying(to:IconSelection())
        let size=min(35,min((width-24)/2,h-30))
        for (index,role) in [IconRole.pictures,.terminal].enumerated() {
            let center=cell.cx+(index==0 ? -1:1)*(size/2+3)
            gpu.face(sample.face(role,system:systemIcons),center,cell.cy-9,size,dark:dark)
        }
        let title=choice.pack == .mojave ? "McMojave":choice.name
        gpu.text(gpu.fitted(title,width-6,11),cell.cx,cell.bottom-15,11,ink,center:true,face:active ? .semibold:.regular)
    }
    let y=r.y+count*(h+gap)+12
    gpu.text("Applies across apps. Individual icons stay as chosen.",r.x+2,y,12,muted,limit:r.w-134)
    smallButton(Box(r.right-120,y-13,120,26),"Icon Studio…"){openPage("iconpreview")}
}
