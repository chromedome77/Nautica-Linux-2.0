// VM repair and RAM-only hardware trials are separate build targets.
#include <dirent.h>
#include <err.h>
#include <fcntl.h>
#include <grp.h>
#include <linux/limits.h>
#include <seccomp.h>
#include <sched.h>
#include <sys/eventfd.h>
#include <sys/mount.h>
#include <sys/prctl.h>
#include <sys/reboot.h>
#include <sys/socket.h>
#include <sys/stat.h>
#include <sys/syscall.h>
#include <sys/utsname.h>
#include <sys/wait.h>
#include <sys/signalfd.h>
#include <unistd.h>

#include <algorithm>
#include <cctype>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <fstream>
#include <string>
#include <vector>

using namespace std;
#define APP "/usr/lib/pacific-native"
#define SERVER APP "/windowserver/labwc"

static void check(bool ok, const char *what) {
    if (!ok) err(1,"%s",what);
}
static string line(const string &path) {
    ifstream f(path);
    string value;
    getline(f,value);
    return value;
}
static void mountfs(const char *type, const char *path, unsigned long flags, const char *opts=nullptr) {
    check(!mount(type,path,type,flags|MS_NOSUID,opts),path);
}
static void private_dir(const char *path) {
    check(!mkdir(path,0700) && !chown(path,1000,1000),path);
}
[[noreturn]] static void launch(const vector<string>& args) {
    vector<char*> argv;
    for (auto &s : args) argv.push_back(const_cast<char*>(s.c_str()));
    argv.push_back(nullptr);
    execv(argv[0],argv.data());
    err(1,"exec %s",argv[0]);
}
static pid_t spawn(const vector<string>& args) {
    pid_t pid=fork();
    check(pid>=0,"fork");
    if (!pid) launch(args);
    return pid;
}
static void finish(pid_t pid) {
    int status;
    check(waitpid(pid,&status,0)==pid,"wait for helper");
    if(status) errx(1,"Startup helper exited with status %d",status);
}
static void coldplug() {
    // Populate the libinput database once, then stop udev.
    pid_t daemon=spawn({"/usr/lib/systemd/systemd-udevd","--children-max=2"});
    for(int i=0;i<200 && access("/run/udev/control",F_OK);i++) usleep(10000);
    finish(spawn({"/usr/bin/udevadm","control","--timeout=5","--ping"}));
    finish(spawn({"/usr/bin/udevadm","trigger","--action=add","--subsystem-match=input","--subsystem-match=drm","--settle"}));
    finish(spawn({"/usr/bin/udevadm","control","--exit"}));
    finish(daemon);
}
static void limit_session(bool online,uid_t user=1000) {
    check(!setgroups(0,nullptr) && !setgid(user) && !setuid(user),"drop privileges");
    check(!prctl(PR_SET_NO_NEW_PRIVS,1,0,0,0),"no new privileges");
    scmp_filter_ctx f=seccomp_init(SCMP_ACT_ALLOW);
    check(f,"seccomp");
    for (int call : {SCMP_SYS(bpf),SCMP_SYS(ptrace),SCMP_SYS(perf_event_open),SCMP_SYS(kexec_load),
                     SCMP_SYS(init_module),SCMP_SYS(finit_module),SCMP_SYS(delete_module),
                     SCMP_SYS(keyctl),SCMP_SYS(userfaultfd),SCMP_SYS(io_uring_setup)})
        check(!seccomp_rule_add(f,SCMP_ACT_ERRNO(EPERM),call,0),"syscall filter");
    if (!online) for (unsigned family : {AF_INET,AF_INET6,AF_PACKET,AF_VSOCK})
        check(!seccomp_rule_add(f,SCMP_ACT_ERRNO(EPERM),SCMP_SYS(socket),1,SCMP_A0(SCMP_CMP_EQ,family)),"socket filter");
    check(!seccomp_load(f),"load filter");
    seccomp_release(f);
    if(!online) check(socket(AF_INET,SOCK_STREAM,0)<0 && errno==EPERM,"network policy");
}
[[noreturn]] static void desktop() {
    const char *display=getenv("WAYLAND_DISPLAY");
    if (getuid()!=1000 || !display || !string(display).starts_with("wayland-") || strchr(display,'/'))
        errx(1,"No local compositor");
    // The Swift client polls stdin for broker replies. This profile has no launch broker.
    int fd=eventfd(0,0);
    check(fd>=0 && dup2(fd,0)==0,"stdin");
    if (fd) close(fd);
    vector<string> args={"/usr/bin/bwrap","--unshare-user","--disable-userns","--unshare-pid","--as-pid-1",
        "--unshare-ipc","--unshare-uts","--die-with-parent","--new-session","--cap-drop","ALL",
        "--ro-bind","/usr/lib","/usr/lib","--ro-bind","/usr/share","/usr/share","--symlink","usr/lib","/lib64",
        "--symlink","usr/lib","/lib","--proc","/proc","--dev","/dev","--tmpfs","/tmp","--tmpfs","/run",
        "--perms","0700","--dir","/run/native-data","--perms","0700","--dir","/run/client",
        "--perms","0700","--dir","/home/nautica","--ro-bind","/run/desktop","/run/desktop",
#ifdef NAUTICA_HARDWARE
        "--ro-bind",APP "/Info.plist","/opt/pacific-native/Info.plist",
#endif
        "--ro-bind",string("/run/seat/")+display,"/run/display","--clearenv","--setenv","HOME","/home/nautica",
        "--setenv","LANG","C.UTF-8","--setenv","XDG_RUNTIME_DIR","/run/client","--setenv","WAYLAND_DISPLAY","/run/display",
        "--setenv","LIBGL_ALWAYS_SOFTWARE","1",
        "--chdir",APP,"--",APP "/PacificNative"};
    // bwrap brings up IPv4 loopback. The original offline kernel has no INET stack.
    // PID 1 already gave this session a fresh network namespace.
    if(!access("/proc/net/tcp",F_OK)) args.insert(args.begin()+1,"--unshare-net");
    if(getenv("NAUTICA_PROOF")) args.insert(args.end()-2,{"--setenv","PACIFIC_PROFILE","1"});
    if(getenv("NAUTICA_PRIMARY"))
        args.insert(args.end()-2,{"--ro-bind","/system/PacificNative",APP "/PacificNative"});
    ifstream file("/etc/views");
    for (string s;getline(file,s);) args.push_back(s);
    launch(args);
}
static void snapshot() {
    DIR *proc=opendir("/proc");
    check(proc,"proc");
    puts("BEGIN TASKS");
    while (auto item=readdir(proc)) {
        if (!isdigit(item->d_name[0])) continue;
        string base=string("/proc/")+item->d_name;
        if (line(base+"/cmdline").empty()) continue;
        ifstream status(base+"/status");
        printf("TASK %s",item->d_name);
        for (string s;getline(status,s);)
            if (s.starts_with("Name:") || s.starts_with("Uid:") || s.starts_with("CapEff:") ||
                s.starts_with("NoNewPrivs:") || s.starts_with("Seccomp:") || s.starts_with("VmRSS:"))
                printf(" %s",s.c_str());
        puts("");
    }
    closedir(proc);
    puts("END TASKS");
}
#include "console.hpp"
#ifdef NAUTICA_HARDWARE
#include "hardware/devices.hpp"
#ifdef NAUTICA_RAM_DESK
#include "startup/repair.hpp"
#endif
#else
#include "recovery.hpp"
#endif
#include "desk_service.hpp"

int main(int argc,char **argv) {
    if (argc==2 && string(argv[1])=="desktop") desktop();
    if (getpid()!=1 || getuid()!=0) return 1;
    setbuf(stdout,nullptr);
    clearenv();
    setenv("PATH","/usr/bin",1);
    setenv("LANG","C.UTF-8",1);
    const unsigned long safe=MS_NODEV|MS_NOEXEC;
    mountfs("sysfs","/sys",safe);
#ifndef NAUTICA_HARDWARE
    if (line("/sys/class/dmi/id/product_name")!="Nautica Boot Test") errx(1,"VM required");
#endif
    // LTS rootfs has no parent mount. Supply a real mount for the desktop's pivot_root.
    mountfs("proc","/proc",safe);
    if (line("/proc/sys/kernel/osrelease").starts_with("6.")) {
        check(!mount("/","/tmp",nullptr,MS_BIND|MS_REC,nullptr) && !chdir("/tmp") &&
              !mount(".","/",nullptr,MS_MOVE,nullptr) && !chroot("."),"root mount");
    }
    mountfs("devtmpfs","/dev",MS_NOEXEC);
    mountfs("tmpfs","/tmp",safe,"mode=1777,size=128m");
    mountfs("tmpfs","/run",safe,"mode=0755,size=64m");
    check(!mkdir("/dev/shm",01777),"shm");
    mountfs("tmpfs","/dev/shm",safe,"mode=1777,size=128m");
    check(!mkdir("/dev/pts",0755),"pts");
    mountfs("devpts","/dev/pts",MS_NOEXEC,"mode=0620,ptmxmode=0666");
    utsname info;
    check(!uname(&info),"uname");
    printf("NAUTICA %s\n",info.release);
    check(activate(screen),"login VT");
    Boot boot;
    bool startup=false;
#ifdef NAUTICA_HARDWARE
    auto command=" "+line("/proc/cmdline")+" ";
    startup=command.find(" nautica.mode=startup ")!=string::npos;
    boot.startup=startup || command.find(" nautica.mode=desk ")!=string::npos;
    if(!access("/etc/nautica/kit.sha256",F_OK))boot.startup=true;
    if(boot.startup){
        boot.titles[4]="Console ready";
        boot.titles[5]=startup?"Hardware tools":boot.plain?"Recovery console":"Recovery Desk";
    }
#endif
    boot.step(1);
    boot.step(2);
#ifdef NAUTICA_HARDWARE
    bool console=boot.startup || command.find(" nautica.mode=console ")!=string::npos;
    constexpr bool primary=false,rescue=false,console_net=false;
    workstation(console,boot.startup);
    // Driver probe can replace the EFI framebuffer with a new DRM card.
    if(boot.startup)boot.display.release();
    appearance(screen);
    boot.step(3);
    ofstream("/run/profile")<<"Hardware trial";
    ofstream("/run/check")<<"RAM only";
#else
    const bool admin=line("/proc/cmdline").find("nautica.mode=repair")!=string::npos;
    const bool stock=line("/proc/cmdline").find("nautica.mode=current")!=string::npos;
    const bool fallback=stock || line("/proc/cmdline").find("nautica.mode=backup")!=string::npos;
    modules("bochs",info.release);
    modules("psmouse",info.release);
    bool console=line("/proc/cmdline").find("nautica.mode=console")!=string::npos;
    if(console)modules("usb_storage",info.release);
    appearance(screen);
    boot.step(3);
    const bool valid=volume(admin);
    const bool direct=console && line("/proc/cmdline").find(" nautica.direct-net=1")!=string::npos;
    const bool rescue=(admin||console) && recovery(info.release,valid,direct);
    if(line("/proc/cmdline").find(" nautica.installer=1")!=string::npos)ofstream("/run/installer")<<"Setup";
    const bool primary=valid && !admin && !fallback && !console;
    const bool console_net=primary && string(info.release).starts_with("7.3.11-nautica-shoal") &&
        line("/proc/cmdline").find(" nautica.console-net=1 ")!=string::npos &&
        recovery(info.release,true) && !access("/sys/class/net/eth0",F_OK);
    printf("CONSOLE NETWORK %s\n",console_net?"enabled":"isolated");
    ofstream("/run/profile")<<(console?"Recovery console":rescue?"Administrative recovery":primary?"Nautica OS":stock?"Distribution kernel":"LTS backup");
    ofstream("/run/check")<<(valid?"System files verified":"System files need review");
    printf("SYSTEM %s PATH %s\n",valid?"verified":"unavailable",primary?"primary":console?"console":rescue?"recovery":"backup");
    modules("uinput",info.release);
#endif
    Chord::setup();
    array<Chord,32> inputs{};
    int hot=inotify_init1(IN_NONBLOCK|IN_CLOEXEC);
    if(hot>=0)inotify_add_watch(hot,"/dev/input",IN_CREATE|IN_DELETE|IN_ATTRIB);
    auto scan=[&](){for(int i=0;i<32;i++)inputs[i].discover(i);};
    scan();
    if (!console) {
        pid_t probe=fork();
        if (!probe) {coldplug();_exit(0);}
        int status=0;
        if(probe<0 || waitpid(probe,&status,0)<0 || status) console=true;
    }
    check(!mount(nullptr,"/sys",nullptr,MS_REMOUNT|MS_RDONLY|MS_NOSUID|safe,nullptr),"sysfs");
    boot.step(4);
    private_dir("/home/nautica");
    private_dir("/run/seat");
    if(!boot.startup){
        check(!mkdir("/run/desktop",0755) && !mkdir("/run/desktop/art",0755),"art");
#ifdef NAUTICA_HARDWARE
        check(!symlink(APP "/Pacific.png","/run/desktop/art/0"),"wallpaper");
        ofstream("/run/desktop/appearance")<<"name\tGuest\nkernel\t"<<info.release
            <<"\nart\tNautica OS Coast\tNautica OS\tlight\nactive\t0\ndark\t0\naccent\tblue\nsystemIconTheme\tMcMojave-circle\npins\tfiles\ttextedit\tpictures\tmath\tstickies\tsettings\n";
#else
        check(!symlink(APP "/LumenOS-Wallpaper-Dark.png","/run/desktop/art/0"),"wallpaper");
        ofstream("/run/desktop/appearance")<<"name\tGuest\nkernel\t"<<info.release
            <<"\nart\tNautica OS Dark\tNautica OS\tdark\nactive\t0\npins\tfiles\ttextedit\tmath\tstickies\n";
#endif
    }
    if(!console) {
        int ready[2];
        check(!pipe(ready),"seat pipe");
        spawn({"/usr/bin/seatd","-g","nautica","-n",to_string(ready[1])});
        close(ready[1]);
        char b;
        pollfd channel{ready[0],POLLIN,0};
        if(poll(&channel,1,3000)<=0 || read(ready[0],&b,1)!=1) console=true;
        close(ready[0]);
    }
    if(console) ofstream("/run/profile")<<(boot.startup?"Recovery Desk":"Recovery console");
    // Preserve a bounded, read-only boot log before dropping privileges.
    ifstream ring("/proc/version");
    ofstream bootlog("/run/startup");
    bootlog<<ring.rdbuf();
    vector<char> logs(128*1024);
    int bytes=syscall(SYS_syslog,3,logs.data(),logs.size());
    if(bytes>0) bootlog.write(logs.data(),bytes);
    bootlog.close();
    check(!mkfifo("/run/power",0600) && !chown("/run/power",0,1000) && !chmod("/run/power",0620),"power fifo");
    int request=open("/run/power",O_RDWR|O_NONBLOCK|O_CLOEXEC);
    check(request>=0,"power request");
    if(Chord::out<0) puts("Shortcut keyboard unavailable");
    boot.step(5);
    boot.step(6);
    pid_t sessions[11]{};
    Desks desks;
    bool preflight=startup && !boot.plain;
#ifdef NAUTICA_RAM_DESK
    bool repairing=false;
    if(auto root=arch_partition();!root.empty())ofstream("/run/arch-root")<<root;
#endif
    if(preflight)boot.display.release();
    auto login=[&](int vt) {
        auto &seat=desks.seat[vt];
        if(vt!=screen || console)seat.create(boot.plain);
        pid_t pid=fork();
        check(pid>=0,"fork");
        if (pid) {
            if(seat.peer>=0){close(seat.peer);seat.peer=-1;}
            sessions[vt]=pid;return;
        }
        sigset_t empty{}; sigemptyset(&empty); sigprocmask(SIG_SETMASK,&empty,nullptr);
        int logfd=fcntl(2,F_DUPFD_CLOEXEC,3);
        if(vt!=screen)appearance(vt);
        if(vt==screen && preflight){
            claim_terminal(vt);
            tcflush(0,TCIFLUSH);
            check(!unshare(CLONE_NEWNET),"startup network namespace");
            limit_session(false,65534);
            seat.inherit();
            dprintf(logfd,"STARTUP UID %d\n",getuid());
            launch({"/usr/bin/nautica-console","--startup"});
        }
#ifdef NAUTICA_RAM_DESK
        // Only this offline archive has a public seat. Never select it by a kernel argument.
        check(vt==screen && console && boot.startup,"offline console");
        claim_terminal(vt);
        ioctl(0,KDSETMODE,KD_TEXT);
        tcflush(0,TCIFLUSH);
        if(repairing){
            repair_arch(logfd);
            sleep(2);
            _exit(0);
        }
#else
        authenticate(vt,logfd,boot.display,boot.startup && !boot.plain);
#endif
        const bool tools=rescue || (console_net && vt!=screen);
        if(!tools) check(!unshare(CLONE_NEWNET),"session network namespace");
        limit_session(tools);
#ifdef NAUTICA_RAM_DESK
        dprintf(logfd,"RAM DESK UID %d\n",getuid());
#endif
        if(tools) {
            setenv("PATH","/rescue/bin:/usr/bin",1);
            setenv("LD_LIBRARY_PATH","/rescue/usr/lib",1);
            setenv("SSL_CERT_FILE","/etc/ssl/certs/ca-certificates.crt",1);
            setenv("TERMINFO","/rescue/usr/share/terminfo",1);
        }
        setenv("HOME","/home/nautica",1);
        setenv("USER","nautica",1);
        check(!chdir("/home/nautica"),"home");
        if (vt!=screen || console) {
            setenv("XDG_RUNTIME_DIR","/run/seat",1);
            setenv("PS1","nautica $ ",1);
            seat.inherit();
            launch({"/usr/bin/nautica-console"});
        }
        check(dup2(logfd,2)==2 && dup2(logfd,1)==1,"serial");
        setenv("XDG_RUNTIME_DIR","/run/seat",1);
        setenv("XDG_DATA_DIRS",APP "/share:/usr/share",1);
        setenv("LIBSEAT_BACKEND","seatd",1);
        setenv("WLR_BACKENDS","drm,libinput",1);
        setenv("WLR_RENDERER","pixman",1);
        setenv("XCURSOR_THEME","Pacific",1);
        setenv("WLR_XWAYLAND","/nonexistent",1);
        if(line("/proc/cmdline").find("nautica.proof=1")!=string::npos) setenv("NAUTICA_PROOF","1",1);
        if(primary) setenv("NAUTICA_PRIMARY","1",1);
        launch({primary?"/system/labwc":SERVER,"-c",primary?"/system/rc.xml":APP "/labwc/rc.xml",
            "-S",rescue?"/rescue/bin/foot --config=/etc/foot.ini -T Recovery --window-size-chars=106x32 -f JetBrainsMono:size=13 /usr/bin/nautica-console":"/init desktop"});
    };
    const bool testing=line("/proc/cmdline").find("nautica.proof=1")!=string::npos;
    sigset_t signals{};
    sigemptyset(&signals);
    sigaddset(&signals,SIGCHLD);
    check(!sigprocmask(SIG_BLOCK,&signals,nullptr),"SIGCHLD");
    int notify=signalfd(-1,&signals,SFD_CLOEXEC|SFD_NONBLOCK);
    check(notify>=0,"child events");
    login(screen);
    boot.display.release();
    int active=screen;
    printf("VT %d\n",screen);
    time_t next=0;
    int changing=0;
    bool off=false;
    for (;;) {
        pollfd p[46]={{notify,POLLIN,0},{request,POLLIN,0},{hot,POLLIN,0}};
        for(int i=0;i<32;i++)p[3+i]={inputs[i].source,POLLIN,0};
        for(int vt=1;vt<=screen;vt++)p[35+vt]={desks.seat[vt].fd,POLLIN,0};
        if(poll(p,46,(changing || (off && desks.job<0))?20:testing?450:-1)>0) {
            char op;
            if(read(request,&op,1)==1 && op=='P')off=true;
            bool refresh=p[2].revents;
            if(refresh){char changes[4096];while(read(hot,changes,sizeof changes)>0){}}
            for(int i=0;i<32;i++)if(p[3+i].revents) {
                auto &in=inputs[i];
                input_event e;
                for(int batch=0;batch<128 && read(in.source,&e,sizeof e)==sizeof e;batch++) {
                    int vt=in.event(e,[&](Message m){if(desks.owner)desks.seat[desks.owner].pointer(m);});
                    if(vt<0){off=true;continue;}
#ifdef NAUTICA_RAM_DESK
                    if(vt!=screen)continue;
#endif
                    if(vt && vt!=active) {
                        desks.hide();
                        if(activate(vt)) {
                            changing=50;
                            if(!sessions[vt])login(vt);
                        } else desks.paint(active);
                    }
                }
                if(p[3+i].revents&(POLLHUP|POLLERR)) {
                    if(in.mouse && desks.owner)desks.seat[desks.owner].pointer({Op::reset});
                    in.reset();close(in.source);in={};refresh=true;
                }
            }
            if(refresh)scan();
            for(int vt=1;vt<=screen;vt++)if(p[35+vt].revents)desks.command(vt,console);
            if(off && desks.job<0) {
                sync();
#ifndef NAUTICA_HARDWARE
                if(!mount(nullptr,"/system",nullptr,MS_REMOUNT|MS_RDONLY|MS_NOSUID|MS_NODEV,nullptr))
                    puts("SYSTEM read-only");
#endif
                sync();
                puts("POWER OFF");
                reboot(RB_POWER_OFF);
            }
            signalfd_siginfo info;
            while(read(notify,&info,sizeof info)==sizeof info) {}

        }
        if(changing) --changing;
        if (int now=current_vt(); now!=active) {
            changing=0;
            active=now;
            if(active>0 && active<=screen)desks.paint(active);
            printf("VT %d\n",active);
        }
        int status;
        pid_t pid;
        while ((pid=waitpid(-1,&status,WNOHANG))>0) {
            if(pid==desks.job){desks.complete(status);if(off){char op='P';ssize_t sent=write(request,&op,1);(void)sent;}continue;}
            for (int vt=1;vt<=screen;++vt) if(sessions[vt]==pid) {
                desks.detach(vt);
                printf("SESSION EXIT %d %d\n",vt,status);
                sessions[vt]=0;
#ifdef NAUTICA_RAM_DESK
                if(repairing)repairing=false;
                else if(!preflight && WIFEXITED(status) && WEXITSTATUS(status)==repairCode &&
                        !access("/run/arch-root",F_OK))repairing=true;
                else
#endif
                if(vt==screen && preflight){
                    preflight=!(WIFEXITED(status) && WEXITSTATUS(status)==openDeskCode);
                    if(WIFEXITED(status) && WEXITSTATUS(status)==restartCode){
                        sync();puts("RESTART");reboot(RB_AUTOBOOT);
                    }
                    if(WIFEXITED(status) && WEXITSTATUS(status)==shutdownCode){
                        sync();puts("POWER OFF");reboot(RB_POWER_OFF);
                    }
                } else if(vt==screen && boot.startup && !boot.plain)preflight=true;
                if(vt==screen && !console && status!=0) {
                    console=true;
                    ofstream("/run/profile")<<"Display stopped - recovery console";
                }
                if(active==vt) login(vt);
            }
        }
        if(testing && time(nullptr)>=next) {snapshot(); next=time(nullptr)+1;}
    }
}
