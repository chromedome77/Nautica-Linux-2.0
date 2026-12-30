// One terminal UI for a real Linux VT and the emergency Wayland terminal.
// Commands are fixed argv vectors. File names and reader output never become commands.
#include <unistd.h>
#include <poll.h>
#include <termios.h>
#include <sys/ioctl.h>
#include <sys/wait.h>
#include <sys/utsname.h>
#include <sys/statvfs.h>
#include <algorithm>
#include <array>
#include <csignal>
#include <filesystem>
#include <fstream>
#include <iostream>
#include <regex>
#include <vector>

using namespace std;
namespace fs=std::filesystem;
static constexpr char cyan[]="\033[1;36m", reset[]="\033[0m", muted[]="\033[36m";
static const char *focus="\033[1;37;44m";
static bool tools,graphic,persistent,installer,hardware;
static int start,col,width,rows;
static string safe(string s) {
    for(auto &c:s) if(c<32 || c>126) c=' ';
    return s;
}
static string first(const string &path) {
    string text;
    getline(ifstream(path),text);
    return safe(text);
}
static void row(int y,string text,const char *style=reset) {
    text.resize(width,' ');
    cout<<"\033["<<start+y<<";"<<col<<"H"<<style<<text<<reset;
}
static void page(const string &title) {
    winsize ws{};
    ioctl(1,TIOCGWINSZ,&ws);
    width=clamp(int(ws.ws_col)-4,36,84);
    col=max(1,(ws.ws_col-width)/2);
    rows=max(20,int(ws.ws_row));
    start=max(1,(rows-22)/2);
    cout<<"\033[?25l\033[H\033[2J";
    row(0,"  Nautica OS     /     "+title,focus);
    row(1,string(width,'-'),muted);
}
static int key() {
    termios saved{};
    if(tcgetattr(0,&saved)) return 'q';
    termios mode=saved;
    mode.c_lflag&=~(ICANON|ECHO);
    mode.c_cc[VMIN]=1;
    mode.c_cc[VTIME]=0;
    cout.flush();
    tcsetattr(0,TCSANOW,&mode);
    char c=0;
    if(read(0,&c,1)!=1) c='q';
    if(c==27) {
        pollfd p{0,POLLIN,0};
        if(poll(&p,1,70)>0) {
            char seq[16];
            ssize_t n=read(0,seq,sizeof seq);
            if(n>=2 && seq[n-1]=='A') c='k';
            else if(n>=2 && seq[n-1]=='B') c='j';
            else c=0;
        } else c='q';
    }
    tcsetattr(0,TCSANOW,&saved);
    return tolower((unsigned char)c);
}
static void clear_screen() {cout<<"\033[0m\033[?25h\033[H\033[2J"<<flush;}
static void back() {cout<<"\n"<<cyan<<"  Press any key to return"<<reset<<flush;key();}
static int run(vector<string> args) {
    vector<char*> argv;
    for(auto &s:args) argv.push_back(s.data());
    argv.push_back(nullptr);
    pid_t child=fork();
    if(!child) {
        signal(SIGINT,SIG_DFL);signal(SIGQUIT,SIG_DFL);
        execv(argv[0],argv.data());_exit(127);
    }
    int status;
    if(child<0 || waitpid(child,&status,0)<0) return -1;
    return status;
}
static void status_page() {
    page("SYSTEM CHECK");
    utsname os{};uname(&os);
    row(3,"  Kernel           "+string(os.release));
    row(4,"  Boot profile     "+first("/run/profile"));
    row(5,"  System files     "+first("/run/check"));
    row(6,"  Console          "+string(ttyname(0)?ttyname(0):"-"));
    row(7,string("  Ethernet         ")+(fs::exists("/sys/class/net/eth0")?"Adapter present":"Offline"));
    row(8,"  Memory           "+first("/proc/meminfo"));
    struct statvfs disk{};
    if(!statvfs(".",&disk))
        row(9,"  Free space       "+to_string(disk.f_bavail*disk.f_frsize/1048576)+" MiB");
    row(11,"  Automated repair",cyan);
    int y=12;
    ifstream log("/run/repairs");
    for(string s;getline(log,s) && y<17;) row(y++,"  "+safe(s));
    if(y==12) row(12,"  No repairs this boot.");
    row(18,"  D   Show boot log             Any other key   Back",muted);
    if(key()=='d') {
        vector<string> lines;
        ifstream log("/run/startup");
        for(string s;getline(log,s);) {
            s=safe(s);
            for(size_t i=0;i<s.size();i+=width-2) lines.push_back(s.substr(i,width-2));
        }
        int offset=max(0,int(lines.size())-15);
        for(;;) {
            page("BOOT LOG");
            for(int i=0;i<15 && offset+i<int(lines.size());++i) row(i+2,"  "+lines[offset+i]);
            row(18,"  Up / Down    Page      H    Start      E    End      Q    Back",cyan);
            int k=key();
            if(k=='q') break;
            if(k=='h') offset=0;
            if(k=='e') offset=max(0,int(lines.size())-15);
            if(k=='k') offset=max(0,offset-15);
            if(k=='j' && offset+15<int(lines.size())) offset+=15;
        }
    }
}
static bool valid(const string &name) {
    static const regex pattern("[a-zA-Z0-9][a-zA-Z0-9_. -]{0,63}");
    return regex_match(name,pattern);
}
#include "paper.hpp"
#include "cabinet.hpp"
#include "startup/verify.hpp"
#include "startup/inventory.hpp"
#include "desk.hpp"
#include "startup/panel.hpp"

static void maintenance(Channel &link,Op op) {
    page(op==Op::usb?"BOOT USB":"SYSTEM REPAIR");
    bool usb=op==Op::usb;
    row(3,usb?(installer?"  Source    Nautica Setup 1.3.0 for a blank disk":"  Source    Independent LTS rescue system"):"  Verify labwc, rc.xml and PacificNative against this boot archive.");
    row(5,usb?(installer?"  Target    Blank 7 GiB virtual USB stick":"  Target    Blank 128 MiB QEMU stick, startup choice 9"):"  Restores mismatches only. Saves previous files. Work stays untouched.");
    row(7,usb?"  No host disks. Reads back the entire stick to check the copy.":"  Start in Console mode to repair when the desktop is down.");
    row(10,usb?"  U   Write boot USB    Other key   Cancel":"  V   Verify only     R   Restore       Other key   Cancel",cyan);
    int k=key();
    if(usb?k!='u':k!='v' && k!='r')return;
    row(12,"  Working...",cyan);cout.flush();
    row(12,"  "+link.job(k=='v'?Op::check:op),cyan);
    back();
}

static void network() {
    clear_screen();
    cout<<cyan<<"  Network check"<<reset<<"\n\n"<<flush;
    run({"/usr/bin/ip","addr"});
    if(fs::exists("/run/hardware")) {
        cout<<"\n  Hardware trial. Links are left unconfigured.";back();return;
    }
    if(fs::exists("/sys/class/net/eth0")) {
        cout<<"\n  Press T to test DNS and HTTPS at example.org. Any other key goes back."<<flush;
        if(key()!='t') return;
        cout<<"\n"<<flush;
        bool ok=!run({"/usr/bin/fetch-image","--test"});
        cout<<(ok?"  HTTPS verified.":"  Check the virtual adapter, DNS and system clock.");
    } else cout<<"\n  Offline. Choose recovery with networking for internet access.";
    back();
}
int main(int argc,char **argv) {
    if(!isatty(0) || !isatty(1) || geteuid()==0) return 1;
    signal(SIGINT,SIG_IGN);signal(SIGQUIT,SIG_IGN);
    setlocale(LC_CTYPE,"");
    if(fs::path(argv[0]).filename()=="nano") {
        if(argc!=2){cerr<<"Usage: nano FILE\n";return 1;}
        fs::path file(argv[1]);
        int dir=open(file.has_parent_path()?file.parent_path().c_str():".",O_DIRECTORY|O_CLOEXEC|O_RDONLY);
        if(dir<0)return 1;
        string name=file.filename();
        int made=openat(dir,name.c_str(),O_CREAT|O_EXCL|O_WRONLY|O_CLOEXEC,0600);
        if(made>=0)close(made);
        return edit_text(dir,name);
    }
    tools=access("/rescue/bin/ai",X_OK)==0;
    graphic=getenv("WAYLAND_DISPLAY");
    error_code ec;
    persistent=fs::is_directory(fs::symlink_status("/system/Work",ec)) && !chdir("/system/Work") && !access(".",W_OK);
    const bool shoal=access("/usr/bin/shoal",X_OK)==0;
    hardware=fs::exists("/run/hardware");
    if(hardware && argc==2 && string(argv[1])=="--startup"){
        Channel channel;
        if(channel.pixels==MAP_FAILED || channel.fd<0)return startup_text();
        return Startup(channel).loop();
    }
    installer=fs::exists("/run/installer");
    const bool kit=hardware && fs::exists("/etc/nautica/kit.sha256");
    vector<pair<string,string>> items={
        {"System check","Kernel, storage and repairs"},
        {"Files and backups","Open, edit or duplicate a file"},
        {"Network",hardware?"Inspect isolated interfaces":"Inspect the link and test HTTPS"},
        {hardware?"Hardware report":"Repair system",hardware?"Drivers and detected devices":"Check or restore the desktop"},
        {"Local AI","Ask Qwen without sending data"},
        {"Web browser",graphic?"Open Tern in a new window":"Read an HTTPS page here"},
        {"Terminal",shoal?"Shoal   /   Type exit to return, or S for basic sh":"Use the shell, then type exit to return"},
        {"Power off",hardware?"Shut down this RAM session":"Save disk changes and stop the guest"},
        {"Boot USB","Create and verify recovery media"}};
    const bool repair=kit && fs::exists("/run/arch-root");
    if(kit){
        items[6].second="Bash and offline tools. Type exit to return.";
        items[0].second="Kernel, memory and boot log";
        items[4]={"Memory spot check","Test 32 MiB with two patterns"};
        items[5]={"Verify files","Check loaded tools and drivers"};
    }
    Channel channel;
    unique_ptr<Desk> desk;
    bool canvas=channel.pixels!=MAP_FAILED;
    if(canvas)desk=make_unique<Desk>(channel);
    int active=0;
    for(;;) {
        int k=0;
        if(canvas){
            k=desk->select();
            if(k=='t'){canvas=false;continue;}
        } else {
        page(shoal?"SHOAL    /    CONSOLE":"RECOVERY");
        row(2,"  "+first("/run/profile")+"    /    "+first("/run/check"),cyan);
        row(3,persistent?"  Your work is saved in /system/Work.":"  Temporary session. Copy your files before shutting down.");
        for(size_t i=0;i<items.size()-hardware;i++) {
            if(hardware && !kit && (i==4 || i==5))continue;
            auto [name,detail]=items[i];name.resize(22,' ');
            if((i==4||i==5)&&!tools && !kit) detail="Available on recovery media";
            row(5+i,"  "+to_string(i+1)+"    "+name+detail,int(i)==active?focus:reset);
        }
        if(!hardware)row(14,"  I    Download ISO / IMG     Use startup choice D to enable internet",muted);
        else row(14,string(width,'-'),muted);
        row(15,kit?"  Up / Down    Select      Enter    Open      Q    Leave Desk":"  Up / Down    Select      Enter    Open      Q    Sign out",cyan);
        if(repair)row(16,"  A    Repair Arch     Sign in to mount /mnt read/write",cyan);
        if(!kit)row(16,"  Shift + Delete + 1-9     Switch consoles");
        if(!kit)row(17,"  Shift + Delete + 0       Return to the main screen");
        if(graphic) row(19,"  Ctrl + Shift + C / V     Copy and paste     Alt + Tab   Switch windows",muted);
        if(desk)row(18,"  G    Return to the recovery desktop",cyan);
        k=key();
        if(k=='g' && desk){canvas=true;continue;}
        }
        if(k=='i' && !hardware){
            clear_screen();
            if(!fs::exists("/sys/class/net/eth0"))cout<<"Offline. Choose D at startup for network access.";
            else if(!persistent)cout<<"Connect the guest Work volume first.";
            else run({"/usr/bin/fetch-image"});
            back();continue;
        }
        if(shoal && k=='s'){clear_screen();run({"/usr/bin/sh","-i"});continue;}
        if(k=='a' && repair){clear_screen();return repairCode;}
        if(k=='q') break;
        int count=hardware?8:9;
        if(k=='k' || k=='j'){
            do active=(active+(k=='k'?count-1:1))%count;
            while(hardware && !kit && (active==4 || active==5));
            continue;
        }
        if(hardware && !kit && (k=='5' || k=='6'))continue;
        if(k>='1'&&k<='0'+count) active=k-'1';
        else if(k!='\n') continue;
        if(active==0) status_page();
        if(active==1) files();
        if(active==2) network();
        if(active==3 && hardware) {
            clear_screen();
            run({"/usr/bin/less","/run/hardware"});
            continue;
        }
        if(active==3) {
            if(channel.fd>=0)maintenance(channel,Op::repair);
            else {clear_screen();cout<<"Start Console to repair the guest files or choose Repair at boot.\n";back();}
        }
        if(active==8 && !hardware)maintenance(channel,Op::usb);
        if(active==4||active==5) {
            clear_screen();
            if(kit)cout<<(active==4?memory_test():verify_kit()?"Recovery files verified.":"Recovery file check failed.");
            else if(!tools) cout<<"Choose Repair or Console with the recovery volume attached.\n";
            else if(active==4) run({"/rescue/bin/ai"});
            else if(!graphic) run({"/usr/bin/reader"});
            else if(!run({"/rescue/bin/browser"})) continue;
            back();
        }
        if(active==7) {
            row(19,"  Save your work first. Press P to power off or any other key to cancel.",cyan);
            if(key()=='p') {sync();ofstream("/run/power")<<"P";pause();}
        }
        if(active==6) {
            clear_screen();cout<<"Type exit to return.\n"<<flush;
            if(kit){
                cout<<"Offline Bash   /   Files in RAM disappear on shutdown.\n"
                      "Disks     lsblk   findmnt   blkid   df -h\n"
                      "System    lspci   lsusb   lsmod   dmesg   ps   top\n"
                      "Files     find    grep    sed     tar     nano   vi     cp   mv\n";
                if(repair)cout<<"To edit Arch, type exit and press A to sign in.\n";
                cout<<flush;
                run({"/usr/bin/bash","--noprofile","--norc","-i"});
            }else if(!shoal || run({"/usr/bin/shoal","-i"})==127*256) run({"/usr/bin/sh","-i"});
        }
    }
    clear_screen();
}
