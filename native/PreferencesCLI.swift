import FoundationEssentials
import Glibc
import PacificNativeKit

func fail(_ why:String)->Never {print(why);exit(1)}
func usage()->Never {
    fail("""
    pacific-native preferences list [DOMAIN]
    pacific-native preferences get DOMAIN KEY
    pacific-native preferences set DOMAIN KEY VALUE
    pacific-native preferences reset DOMAIN [KEY]
    Use a short domain name, such as network. Boolean values are 0 and 1.
    """)
}

let args=Array(CommandLine.arguments.dropFirst())
guard let action=args.first,["list","get","set","reset"].contains(action) else {usage()}
func authenticate() {
    guard let group=getgrnam("wheel") else {fail("No administrator group available.")}
    let wheel=group.pointee.gr_gid
    let n=getgroups(0,nil)
    guard n>=0 else {fail("Cannot verify account.")}
    var groups=[gid_t](repeating:0,count:Int(n))
    guard getgroups(n,&groups)==n,groups.contains(wheel) || getgid()==wheel else {fail("An administrator account is required.")}
    let task=fork()
    if task==0 {
        let args:[UnsafeMutablePointer<CChar>?]=[strdup("/usr/bin/sudo"),strdup("-v"),nil]
        let env:[UnsafeMutablePointer<CChar>?]=[strdup("PATH=/usr/bin"),strdup("LC_ALL=C.UTF-8"),nil]
        _=execve("/usr/bin/sudo",args,env)
        _exit(1)
    }
    var result:Int32=0
    guard task>0,waitpid(task,&result,0)==task,result==0 else {fail("Administrator approval required. No preferences changed.")}
}
let uid=getuid()
guard uid != 0,geteuid()==uid else {fail("Use the desktop account. This command never runs as root.")}
guard let account=getpwuid(uid) else {fail("Account not found.")}
let home=String(cString:account.pointee.pw_dir)
let executable=URL(fileURLWithPath:"/proc/self/exe").resolvingSymlinksInPath().deletingLastPathComponent()
do {
    let book=try PreferenceCatalog(Data(contentsOf:executable.appendingPathComponent("icons/PreferenceDefaults.plist")))
    let db=try PacificPreferences(root:home+"/.local/share/pacific-native")
    if action=="list" && args.count==1 {
        for name in PacificPreferences.domains {print(name.dropFirst(12))}
        exit(0)
    }
    guard args.count>=2 else {usage()}
    let name="org.pacific."+args[1]
    guard let rows=book.sections[name] else {fail("Unknown preference domain.")}
    let saved=try db.values(name)
    let allowed=rows.filter{args.count==2 || $0.key==args[2]}
    guard !allowed.isEmpty else {fail("Unknown or protected preference.")}
    switch (action,args.count) {
    case ("list",2),("get",3):
        for row in allowed {
            let raw=try db.value(row.key,in:name)
            let text=raw.map{row.choices.contains($0) ? PreferenceField.text($0):"invalid"} ?? "inherited"
            print("\(row.key) = \(text)   default \(PreferenceField.text(row.value))   choices \(row.choices.map(PreferenceField.text).joined(separator:", "))")
        }
    case ("set",4):
        guard let value=allowed[0].parse(args[3]) else {fail("Value outside allowed choices.")}
        authenticate()
        try book.commit(db,name,[args[2]:value],expecting:saved)
    case ("reset",2),("reset",3):
        authenticate()
        try book.commit(db,name,Dictionary(uniqueKeysWithValues:allowed.map{($0.key,$0.value)}),expecting:saved)
    default:usage()
    }
} catch {fail("Could not read or commit preferences. Check file permissions, format and concurrent edits.")}
