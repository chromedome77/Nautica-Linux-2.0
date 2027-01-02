import Glibc
import FoundationEssentials

// No ambient display, D-Bus, clipboard, HOME or input tools. All child
// processes belong to this one private desktop. Never drive a user's seat.
func spawn(_ args:[String],_ env:[String])->pid_t {
    var argv=args.map{strdup($0)}+[nil],envp=env.map{strdup($0)}+[nil]
    defer {for p in argv+envp {free(p)}}
    var pid:pid_t=0
    let status=posix_spawn(&pid,args[0],nil,nil,&argv,&envp)
    return status==0 ? pid : -1
}
func stop(_ pid:pid_t) {
    guard pid>0 else {return}
    var status:Int32=0
    if waitpid(pid,&status,WNOHANG) != 0 {return}
    kill(pid,SIGTERM)
    for _ in 0..<40 {
        if waitpid(pid,&status,WNOHANG) != 0 {return}
        usleep(50000)
    }
    kill(pid,SIGKILL)
    _=waitpid(pid,&status,0)
}
func run(_ args:[String],_ env:[String])->Bool {
    let pid=spawn(args,env)
    guard pid>0 else {return false}
    var status:Int32=0
    for _ in 0..<100 {
        let result=waitpid(pid,&status,WNOHANG)
        if result != 0 {return result==pid && status==0}
        usleep(20000)
    }
    stop(pid)
    return false
}
func pilot()->Bool {
    guard geteuid() != 0,CommandLine.arguments.count==1 else {return false}
    var buffer=[CChar](repeating:0,count:4096)
    let count=readlink("/proc/self/exe",&buffer,buffer.count-1)
    guard count>0,count<4095 else {return false}
    let root=URL(fileURLWithPath:String(cString:buffer)).deletingLastPathComponent().deletingLastPathComponent().path
    var pattern=Array("/tmp/pacific-pilot-swift-XXXXXX".utf8CString)
    guard mkdtemp(&pattern) != nil else {return false}
    let tmp=String(cString:pattern)
    let env=["PATH=/usr/bin","LANG=C.UTF-8","HOME="+tmp,"XDG_RUNTIME_DIR="+tmp,"XDG_CONFIG_HOME="+tmp,
             "XDG_CACHE_HOME="+tmp,"XDG_DATA_HOME="+tmp,"XDG_CONFIG_DIRS="+tmp,"PACIFIC_TEST=1"]
    defer {_=run(["/usr/bin/rm","-rf","--",tmp],env)}
    let server=spawn(["/usr/bin/labwc","-C",root+"/lib/pacific-native/labwc"],
                     env+["WLR_BACKENDS=headless","WLR_HEADLESS_OUTPUTS=1","WLR_RENDERER=pixman","WLR_XWAYLAND=/usr/bin/false"])
    guard server>0 else {return false}
    var running=true
    defer {if running {stop(server)}}
    var socket=""
    for _ in 0..<100 {
        for index in 0...8 {
            let name="wayland-"+String(index)
            var s=stat()
            if lstat(tmp+"/"+name,&s)==0,s.st_mode & S_IFMT==S_IFSOCK {socket=name;break}
        }
        if !socket.isEmpty {break}
        usleep(50000)
    }
    guard !socket.isEmpty else {return false}
    let client=env+["WAYLAND_DISPLAY="+socket]
    let desktop=spawn([root+"/bin/pacific-native","window","--software"],client)
    guard desktop>0 else {return false}
    defer {
        stop(server)
        running=false
        usleep(450000)
        stop(desktop)
    }
    let frame=tmp+"/frame.ppm"
    for _ in 0..<22 {
        usleep(330000)
        if run(["/usr/bin/grim","-s","0.2","-t","ppm",frame],client),
           let image=try? Data(contentsOf:URL(fileURLWithPath:frame)),image.count>16000,
           Set(image.dropFirst(100)).count>64 {
            print("Pacific-Native drew a frame on a private headless Wayland desktop.")
            return true
        }
    }
    return false
}
if !pilot() {
    print("Headless check failed. Check Labwc, Grim, user namespaces and the software graphics driver.")
    exit(1)
}
