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
static bool tools,graphic,persistent;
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
static void files() {
    size_t cursor=0;
    string notice;
    for(;;) {
        vector<string> names;
        error_code ec;
        for(const auto &e:fs::directory_iterator(".",ec)) {
            auto name=e.path().filename().string();
            if(valid(name) && fs::is_regular_file(e.symlink_status(ec))) names.push_back(name);
            if(names.size()==512) break;
        }
        sort(names.begin(),names.end());
        if(cursor>=names.size()) cursor=0;
        page("FILES AND BACKUPS");
        row(2,persistent?"  /system/Work    Saved on the guest disk":"  Temporary files    Lost on power off",cyan);
        if(names.empty()) row(5,"  No files here yet. Press N to create one.");
        for(size_t i=cursor/10*10;i<min(names.size(),cursor/10*10+10);++i)
            row(4+i%10,"   "+names[i],i==cursor?focus:reset);
        row(15,"  "+notice,cyan);
        row(17,"  N  New     Enter  Edit     C  Copy file     Q  Back");
        row(18,tools?"  Nano     Alt+A mark, Alt+6 copy, Ctrl+U paste, Ctrl+S save":"  Vi     I to insert, Esc then :wq to save and close",muted);
        int k=key();
        notice.clear();
        if(k=='q') return;
        if(k=='j' && cursor+1<names.size()) ++cursor;
        if(k=='k' && cursor) --cursor;
        if(k=='n' || (k=='\n' && !names.empty())) {
            string name;
            if(k=='n') {
                row(15,"  New file name   ");
                cout<<"\033["<<start+15<<";"<<col+18<<"H\033[?25h"<<flush;
                getline(cin,name);
                if(!valid(name)||fs::symlink_status(name,ec).type()!=fs::file_type::not_found) {
                    notice="Use a new name starting with a letter or number."; continue;
                }
            } else name=names[cursor];
            clear_screen();
            if(run({tools?"/rescue/bin/nano":"/usr/bin/vi","./"+name})) {cout<<"Editor closed.\n";back();}
            if(fs::is_regular_file(fs::symlink_status(name,ec))) cursor=lower_bound(names.begin(),names.end(),name)-names.begin();
            sync();
        } else if(k=='c' && !names.empty()) {
            string copy=names[cursor]+".bak";
            if(!valid(copy) || !fs::copy_file(names[cursor],copy,fs::copy_options::none,ec))
                notice="Copy stopped. Check name length, free space or an existing backup.";
            else {sync();notice="Saved "+copy;}
        }
    }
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
        bool ok=!run({"/rescue/bin/curl","--fail","-sS","--max-time","10","-o","/dev/null","https://example.org/"});
        cout<<(ok?"  HTTPS verified.":"  Check the virtual adapter, DNS and system clock.");
    } else cout<<"\n  Offline. Choose recovery with networking for internet access.";
    back();
}
int main() {
    if(!isatty(0) || !isatty(1) || geteuid()==0) return 1;
    signal(SIGINT,SIG_IGN);signal(SIGQUIT,SIG_IGN);
    tools=access("/rescue/bin/ai",X_OK)==0;
    graphic=getenv("WAYLAND_DISPLAY");
    error_code ec;
    persistent=fs::is_directory(fs::symlink_status("/system/Work",ec)) && !chdir("/system/Work") && !access(".",W_OK);
    const bool shoal=access("/usr/bin/shoal",X_OK)==0;
    const bool hardware=fs::exists("/run/hardware");
    const vector<pair<string,string>> items={
        {"System check","Kernel, storage and repairs"},
        {"Files and backups","Open, edit or duplicate a file"},
        {"Network","Inspect the link and test HTTPS"},
        {hardware?"Hardware report":"Repair guide",hardware?"Drivers and detected devices":"What can be restored"},
        {"Local AI","Ask Qwen without sending data"},
        {"Web browser",graphic?"Open Tern in a new window":"Read an HTTPS page here"},
        {"Terminal",shoal?"Shoal   /   Type exit to return, or S for basic sh":"Use the shell, then type exit to return"},
        {"Power off",hardware?"Shut down this RAM session":"Save disk changes and stop the guest"}};
    int active=0;
    for(;;) {
        page(shoal?"SHOAL    /    CONSOLE":"RECOVERY");
        row(2,"  "+first("/run/profile")+"    /    "+first("/run/check"),cyan);
        row(3,persistent?"  Your work is saved in /system/Work.":"  Temporary session. Copy your files before shutting down.");
        for(size_t i=0;i<items.size();i++) {
            auto [name,detail]=items[i];name.resize(22,' ');
            if((i==4||i==5)&&!tools) detail="Available on recovery media";
            row(5+i,"  "+to_string(i+1)+"    "+name+detail,int(i)==active?focus:reset);
        }
        row(13,string(width,'-'),muted);
        row(14,"  Up / Down    Select      Enter    Open      Q    Sign out",cyan);
        row(16,"  Shift + Delete + 1-9     Switch consoles");
        row(17,"  Shift + Delete + 0       Return to the main screen");
        if(graphic) row(19,"  Ctrl + Shift + C / V     Copy and paste     Alt + Tab   Switch windows",muted);
        int k=key();
        if(shoal && k=='s'){clear_screen();run({"/usr/bin/sh","-i"});continue;}
        if(k=='q') break;
        if(k=='k') {active=(active+7)%8;continue;}
        if(k=='j') {active=(active+1)%8;continue;}
        if(k>='1'&&k<='8') active=k-'1';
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
            clear_screen();
            cout<<"\n  Startup repair\n\n  1. Choose Backup to start the LTS kernel and built-in desktop.\n"
                  "  2. Save a copy of your files. Power off before changing profiles.\n"
                  "  3. Repair uses the LTS kernel and a clean copy of the system files.\n"
                  "     It checks labwc, rc.xml and PacificNative. Replaced files stay\n"
                  "     beside the originals with a .previous suffix. It never replaces\n"
                  "     an existing backup. Your Work folder is separate.\n"
                  "  4. Open System check for the result. Start Normal to verify.\n\n"
                  "  If graphics fail, choose Console to use these tools without Wayland.\n";
            back();
        }
        if(active==4||active==5) {
            clear_screen();
            if(!tools) cout<<"Choose Repair or Console with the recovery volume attached.\n";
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
            if(!shoal || run({"/usr/bin/shoal","-i"})==127*256) run({"/usr/bin/sh","-i"});
        }
    }
    clear_screen();
}
