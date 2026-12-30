import PacificWidgets
import Glibc

// A fixed-choice front end. Authentication and installation stay in the terminal.
final class Setup: Window {
    let specs = Array(CommandLine.arguments.dropFirst().prefix(4))
    let choices = ["Guided installation", "Automatic installation", "Check only"]
    let details = ["Confirm at startup and keep your existing accounts.",
                   "Save your owner code now. Set an admin password at first boot.",
                   "Verify the offline desktop without scheduling installation."]
    let actions = ["interactive","auto","check"]
    let autoOK = CommandLine.arguments.last != "existing"
    var selected = 0
    var focus = 0
    var result = ""
    init() { super.init("Nautica Setup", 628, 540) }

    func choose(_ index:Int) {
        if index == 1 && !autoOK { return }
        selected = index
        focus = 0
        dirty = true
    }
    func advance() {
        result = actions[selected]
        close()
    }
    override var menuCommands: [AppCommand] {
        [menuKey("File","Continue","Return",13,mods:0),
         menuKey("Setup","Guided Installation","⌘1",49,checked:selected==0),
         menuKey("Setup","Automatic Installation","⌘2",50,enabled:autoOK,checked:selected==1),
         menuKey("Setup","Check Only","⌘3",51,checked:selected==2),
         menuKey("Setup","Cancel","Esc",27,mods:0)]
    }
    var next:Box { Box(bounds.w-158, bounds.h-59, 130, 34) }
    var back:Box { Box(bounds.w-260, bounds.h-59, 90, 34) }
    func row(_ i:Int)->Box { Box(28,238+i*64,bounds.w-56,56) }
    override func draw() {
        chrome("Nautica Setup",resizable:false)
        let w=bounds.w
        Box(28,55,w-56,32).text("Set up Nautica Linux 2.0",24,0x102b43,700)
        Box(28,94,w-56,124).fill(0x113957,14,to:0x116c77)
        for (i,line) in specs.enumerated() {
            Box(46,104+26*i,w-96,25).text(line,13,0xffffff,i==0 ? 650:450)
        }
        for i in 0..<3 {
            let r=row(i), active=selected==i, disabled=i==1 && !autoOK
            r.fill(active && focus==0 ? 0x127a8c:0xd7dfe4,10)
            r.inset(active && focus==0 ? 2:1).fill(active ? 0xe3f3f4:0xffffff,9)
            let mark=Box(r.x+16,r.y+19,18,18)
            mark.fill(active ? 0x117a89:0xb7c4d3,9)
            mark.inset(active ? 5:2).fill(0xffffff,8)
            Box(r.x+48,r.y+5,r.w-60,22).text(choices[i],14,disabled ? 0x808388:0x142b3d,650)
            Box(r.x+48,r.y+26,r.w-60,22).text(disabled ? "An admin account, group or home already exists." : details[i],12,0x445b68)
        }
        Box(28,432,w-56,26).text("Continuing opens terminal checks. You control the restart.",13,0x425664)
        back.button("Cancel",focused:focus==1)
        next.button(selected==2 ? "Run checks":"Continue",primary:true,focused:focus==2)
    }
    override func handle(_ e:Event) {
        if lights(e,resizable:false) { return }
        for i in 0..<3 where e.clicked(row(i)) { choose(i) }
        if e.clicked(next) { advance(); return }
        if e.clicked(back) { close(); return }
        guard e.kind==7 else { return }
        switch e.key {
        case 27: close()
        case 9: focus=(focus+(e.shift ? 2:1))%3
        case 13,32: if focus==1 { close() } else { advance() }
        case Key.left,Key.up,Key.right,Key.down:
            let step = e.key==Key.up || e.key==Key.left ? 2:1
            var index=(selected+step)%3
            if !autoOK && index==1 { index=(index+step)%3 }
            choose(index)
        case 49...51: choose(e.key-49)
        default: break
        }
    }
}
let setup = Setup()
let status = setup.run()
if !setup.result.isEmpty { print(setup.result) }
exit(status)
