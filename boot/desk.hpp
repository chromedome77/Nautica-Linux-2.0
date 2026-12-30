#include "desk_wire.hpp"
#include "coast.hpp"
#include <sys/socket.h>
#include <functional>

struct Channel {
    int fd=-1;
    void *pixels=MAP_FAILED;
    Channel(){
        auto take=[](const char *name) {
            if(!getenv(name))return -1;
            int n=atoi(getenv(name));unsetenv(name);
            return n>=3 && !fcntl(n,F_SETFD,FD_CLOEXEC)?n:-1;
        };
        fd=take("NAUTICA_CHANNEL");
        int m=take("NAUTICA_CANVAS");
        struct stat st{};
        if(m>=0 && !fstat(m,&st) && st.st_size==deskBytes)pixels=mmap(nullptr,deskBytes,PROT_WRITE|PROT_READ,MAP_SHARED,m,0);
        if(m>=0)close(m);
    }
    bool tell(Op op) {
        Message m{op};
        return fd>=0 && send(fd,&m,sizeof m,MSG_NOSIGNAL)==sizeof m;
    }
    // One outstanding pointer packet can arrive while init owns the canvas.
    // Keep it unacknowledged until the event loop actually takes it.
    Message pending{};
    bool queued=false;
    int wait(pollfd *p,int timeout){
        int n=poll(p,2,queued?0:timeout);
        if(queued){p[0].revents|=POLLIN;return 1;}
        return n;
    }
    Message readPacket(){
        Message m{};
        if(recv(fd,&m,sizeof m,0)==sizeof m)return m;
        fd=-1;return {Op::text};
    }
    Message receive(){
        auto m=queued?pending:readPacket();queued=false;
        if(m.op==Op::move || m.op==Op::reset)tell(Op::consumed);
        return m;
    }
    bool present(){
        if(!tell(Op::paint))return false;
        for(;;){
            auto m=readPacket();
            if(m.op==Op::ready)return true;
            if(queued || (m.op!=Op::move && m.op!=Op::reset))return false;
            pending=m;queued=true;
        }
    }
    int request(Op op,Op expected){
        if(!tell(op))return -1;
        while(fd>=0){
            auto m=receive();
            if(m.op==expected)return m.x;
            if(m.op==Op::text && op==Op::open)return -1;
        }
        return -1;
    }
    string job(Op op){
        int rc=request(op,Op::result);
        if(rc==2)return "Close the main desktop or wait for the active job.";
        if(rc && op==Op::usb)return "Copy stopped. Start with a new blank virtual USB.";
        if(rc)return "Check failed. Review the disk and any previous backup.";
        if(op==Op::usb)return "Boot USB created. Read-back matches the source.";
        return op==Op::repair?"Repair complete. All three files verified.":"All three system files match the recovery archive.";
    }
};
struct Desk:Drawing {
    enum {Raise=400,Close,Grip,Zoom,Row,Open,Confirm,Cancel,Check,Log,SignOut,Plain,Memory,Arch};
    struct Window {int id;Rect r;Rect restore{};};
    struct Hit {Rect r;int which,action,index;};
    vector<Window> windows;
    vector<Hit> hits;
    Hit drag{};
    int x=878,y=408,x0=0,y0=0,modal=0,leave=0,logOffset=0;
    bool down=false,online=fs::exists("/sys/class/net/eth0");
    Rect original{};
    Channel &link;
    Cabinet files;
    vector<string> logs,preview;
    cairo_surface_t *cache=nullptr;
    time_t measured=0;
    bool rich=false;
    bool kit=hardware && fs::exists("/etc/nautica/kit.sha256");
    bool repair=kit && fs::exists("/run/arch-root");
    void memory(){
        time_t now=time(nullptr);
        if(measured && now<measured+5)return;
        measured=now;
        ifstream in("/proc/meminfo");
        long available=0;
        for(string line;getline(in,line);)if(line.starts_with("MemAvailable:")){
            istringstream(line.substr(13))>>available;break;
        }
        bool expand=available>=(rich?1024:2048)*1024L;
        if(expand==rich && !logs.empty())return;
        rich=expand;
        if(cache){cairo_surface_destroy(cache);cache=nullptr;}
        if(rich) {
            cache=cairo_image_surface_create(CAIRO_FORMAT_RGB24,deskWidth,deskHeight);
            if(cairo_surface_status(cache)!=CAIRO_STATUS_SUCCESS){cairo_surface_destroy(cache);cache=nullptr;rich=false;}
            else {
                auto main=c;c=cairo_create(cache);cairo_set_line_join(c,CAIRO_LINE_JOIN_ROUND);cairo_set_line_cap(c,CAIRO_LINE_CAP_ROUND);
                coast();cairo_destroy(c);c=main;
            }
        }
        logs.clear();
        ifstream input("/run/startup");
        if(!rich && input.seekg(0,ios::end).tellg()>16384)input.seekg(-16384,ios::end);
        else input.seekg(0);
        for(string s;getline(input,s);)logs.push_back(safe(s));
        logOffset=max(0,int(logs.size())-10);
        peek();
    }
    ~Desk(){if(cache)cairo_surface_destroy(cache);}
    size_t lastRevision=0,lastSelected=0;
    void peek(){
        if(rich && lastRevision==files.revision && lastSelected==files.selected)return;
        lastRevision=rich?files.revision:0;lastSelected=files.selected;
        preview.clear();
        if(!rich || files.selected>=files.items.size())return;
        auto &item=files.items[files.selected];
        if(item.folder || item.size>65536)return;
        auto content=read_text(files.dir(),item.name);
        if(!content)return;
        istringstream input(*content);
        for(string s;preview.size()<14 && getline(input,s);)preview.push_back(safe(s.substr(0,128)));
    }
    string notice,vt,ramCheck,fileCheck;
    array<string,11> names={"Recovery Desk","System Check","Files","Network","Repair System","Local AI","Web Reader","Terminal","Power Off","Boot USB","Boot Log"};
    explicit Desk(Channel &l):Drawing(l.pixels),link(l) {
        vt=ttyname(0)?ttyname(0):"TTY";
        auto i=vt.find_last_of('/');
        if(i!=string::npos)vt=vt.substr(i+1);
        memory();
        if(hardware)names[4]="Hardware report";
        if(installer)names[9]="Install USB";
        open(0);
    }
    void open(int id){
        if((hardware && id==9) || (!tools && (id==5 || id==6)))return;
        if(hardware && id==4){leave='4';return;}
        if(id==5 || id==6 || id==7){leave='0'+id;return;}
        if(id==8 || id==SignOut){modal=id;return;}
        if(id==2){files.refresh();peek();}
        notice.clear();
        auto found=find_if(windows.begin(),windows.end(),[&](Window &w){return w.id==id;});
        if(found!=windows.end()){rotate(found,found+1,windows.end());return;}
        int n=windows.size()%4;
        Rect r=id==0?Rect{303,166,674,422}:Rect{190+n*64,98+n*31,id==2?768:660,id==2?463:400};
        windows.push_back({id,r,{}});
    }
    void target(Rect r,int act,int id=-1,int i=0){hits.push_back({r,id,act,i});}
    void button(Rect r,string label,int action,bool primary=false) {
        bool hover=r.has(x,y);
        box(r,primary?blue:hover?sky:paper,ink,6,2);
        text(r.x+r.w/2,r.y+r.h/2+5,label,15,true,primary?0xffffff:ink,true);
        target(r,action);
    }
    void background() {
        memory();
        if(cache){cairo_set_source_surface(c,cache,0,0);cairo_paint(c);}else coast();
        box({-2,-2,1284,40},cream,ink,0,2.5);
        text(25,26,"Nautica OS",19,true);
        target({10,1,133,35},0);
        int a=158;
        for(auto [title,id]:vector<pair<string,int>>{{"Files",2},{"System",1},{"Terminal",7},{"Text mode",Plain},{kit?"Leave Desk":"Sign out",SignOut}}) {
            int w=title.size()*9+38;
            Rect r{a,4,w,30};
            if(r.has(x,y))box(r,mint,-1);
            text(a+w/2,25,title,16,true,ink,true);target(r,id);a+=w;
        }
        text(970,25,rich?"Expanded":"Compact",15,true,ink,true);
        dot(1020,19,5,online?mint:gold,ink,1.5);
        text(1035,25,online?"Ethernet":"Offline",15,true);
        text(1130,25,vt,15,true);
        time_t now=time(nullptr);char clock[12];strftime(clock,sizeof clock,"%H:%M",gmtime(&now));
        text(1209,25,clock,15,true);
        int i=0;
        for(int id:{2,7,10,9,4,6}){
            int u=i<3?76:1202,v=102+(i%3)*130;i++;
            if((hardware && id==9) || (!tools && id==6))continue;
            Rect r{u-67,v-42,134,106};
            if(r.has(x,y))box(r,paper,ink,12,1.6);
            icon(id,u,v,62);text(u,v+53,names[id],15,true,ink,true);target(r,id);
        }
        vector<int> icons={0,2,4};
        if(!hardware)icons.push_back(9);
        icons.insert(icons.end(),{7,3});
        if(tools)icons.insert(icons.end(),{5,6});
        icons.push_back(8);
        int w=int(icons.size())*72+9;
        box({645-w/2,712,w,80},ink,ink,20);box({640-w/2,706,w,80},paper,ink,20,2.6);
        i=0;
        for(int id:icons){
            int u=640-w/2+41+i*72;i++;
            Rect r{u-33,711,66,69};
            bool over=r.has(x,y);
            if(over)box(r,sky,-1,11);
            icon(id,u,744,over?58:49);target(r,id);
            for(auto &w:windows)if(w.id==id)dot(u,776,3,ink,-1);
            if(over){box({u-74,660,148,33},paper);text(u,682,names[id],15,true,ink,true);}
        }
    }
    void welcome(Rect r) {
        int X=r.x+26,Y=r.y+62;
        int art=r.w*34/100;
        Rect panel{X,Y,art,r.h-91};
        box(panel,0xbde5df,ink,9,2);
        cairo_save(c);cairo_translate(c,X+art/2.,Y+panel.h/2.);
        double z=min(art/220.,panel.h/305.);
        cairo_scale(c,z,z);
        for(int i:{-1,1})for(int j:{-1,1}){
            int a=i*77,b=j*120;
            line(a-5,b,a+5,b,ink,1.7);line(a,b-5,a,b+5,ink,1.7);
        }
        dot(0,-20,86,0xffe3a4,-1);
        for(int i=0;i<4;i++){
            int y=61+i*14;
            for(int j=-3;j<3;j++){
                int x=j*28;
                cairo_move_to(c,x,y);cairo_curve_to(c,x+11,y-11,x+15,y+11,x+28,y);finish(-1,0x548786,2.7);
            }
        }
        icon(0,-7,-24,143);icon(4,52,38,66);
        cairo_restore(c);
        X+=art+28;
        int w=r.x+r.w-X-28;
        text(X,Y+34,"Recovery Desk",30,true);
        text(X,Y+65,persistent?"Work is saved on the guest disk.":"Temporary session in memory.",16);
        line(X,Y+88,X+w,Y+88,ink,1.5);
        bool ok=first("/run/check")=="System files verified";
        dot(X+9,Y+116,8,ok?mint:peach);
        text(X+28,Y+122,kit?"Offline recovery in RAM":hardware?"RAM-only hardware trial":ok?"System files verified":"System files need review",17,true);
        text(X,Y+156,kit?(repair?"Sign in to mount Arch read/write at /mnt.":"No matching Arch partition. Disks offline."):rich?"File previews and extended log enabled.":"Compact mode. Tools load on demand.",16);
        int h=(w-12)/2,b=r.y+r.h-128;
        button({X,b,h,41},kit?"7    Terminal":"System Check",kit?7:1,true);
        button({X+h+12,b,h,41},"Files",2);
        button({X,b+52,h,41},repair?"A    Repair Arch":names[4],repair?Arch:4);
        button({X+h+12,b+52,h,41},hardware?"Boot Log":names[9],hardware?10:9);
    }
    void manager(Rect r) {
        auto &f=files;
        int a=r.x+17,b=r.y+55;
        button({a,b,65,33},"Up",'b');
        text(a+84,b+23,f.location(),17,true,ink,false,r.w-125);
        b+=47;
        int u=a;
        for(auto [label,key]:vector<pair<string,int>>{{"New file",'n'},{"Folder",'f'},{"Rename",'r'},{"Copy",'y'},{"Move",'m'},{"Paste",'v'},{"Backup",'c'}}){
            int w=key=='n'||key=='r'||key=='c'?84:69;
            button({u,b,w,32},label,key);u+=w+7;
        }
        b+=46;
        box({a,b,r.w-34,r.h-217},0xfffdf6,ink,4,1.5);
        int count=(r.h-224)/32;
        bool show=rich && !preview.empty() && r.w>=715;
        int span=show?r.w-300:r.w;
        if(show){
            line(a+span-34,b,a+span-34,b+r.h-217);
            text(a+span-18,b+26,"Preview",15,true);
            int y=b+52;
            for(auto &v:preview){if(y>b+r.h-228)break;text(a+span-18,y,v,14,false,ink,false,264);y+=22;}
        }
        size_t from=f.selected/count*count;
        for(int j=0;j<count && from+j<f.items.size();j++){
            int index=from+j;
            auto &v=f.items[index];
            Rect row{a+3,b+3+j*32,span-40,32};
            if(size_t(index)==f.selected)box(row,sky,-1,3);
            icon(v.folder?2:10,a+24,row.y+16,26);
            text(a+49,row.y+22,v.name,16,v.folder,ink,false,span-240);
            text(r.x+span-183,row.y+22,v.folder?"Folder":to_string(v.size)+" bytes",14);
            target(row,Row,2,index);
        }
        if(f.items.empty())text(a+24,b+39,"This folder is empty.",16);
        text(a,r.y+r.h-30,f.notice.empty()?to_string(f.items.size())+(f.items.size()==1?" item    /    ":" items    /    ")+(persistent?"Guest disk":"In memory"):f.notice,14,true,ink,false,r.w-195);
        button({r.x+r.w-140,r.y+r.h-51,102,33},"Open",Open,true);
    }
    void panel(Window w) {
        auto r=w.r;int id=w.id;
        int a=r.x+25,b=r.y+80;
        if(id==0){welcome(r);return;}
        if(id==2){manager(r);return;}
        if(id==10){
            int count=(r.h-115)/23;
            logOffset=clamp(logOffset,0,max(0,int(logs.size())-count));
            for(int i=0;i<count && i+logOffset<int(logs.size());i++)
                text(a,b+i*23,logs[i+logOffset],14,false,ink,false,r.w-48);
            button({a,r.y+r.h-48,85,32},"Earlier",PageUp);
            button({a+99,r.y+r.h-48,85,32},"Later",PageDown);return;
        }
        icon(id,a+32,b+5,64);
        text(a+83,b+13,names[id],25,true);b+=74;
        auto row=[&](string str){text(a,b,str,16,false,ink,false,r.w-48);b+=28;};
        string action;
        if(id==1){
            utsname os{};uname(&os);
            if(kit){
                row(string("Linux ")+os.release+"    /    "+(fs::exists("/sys/firmware/efi")?"UEFI":"Legacy"));
                row("Available memory     "+Inventory::capacity(Inventory::memory("MemAvailable")));
                row("CPU temperature     "+Inventory::temperature());
                int bottom=r.y+r.h;
                auto result=[&](int y,string title,const string &value){
                    bool ready=!value.empty();
                    bool good=value.starts_with("Passed");
                    dot(a+8,y-5,6,!ready?sky:good?mint:peach,ink,1.5);
                    text(a+24,y,title,15,true);
                    text(a+187,y,ready?value:"Not checked",15,false,ink,false,r.w-225);
                };
                result(bottom-108,"Memory sample",ramCheck);
                result(bottom-82,"Recovery files",fileCheck);
                button({a,bottom-60,120,36},"Boot Log",10);
                button({r.x+r.w-367,bottom-60,165,36},"M   Test memory",Memory);
                button({r.x+r.w-190,bottom-60,165,36},"V   Verify files",Check,true);
                return;
            }
            struct statvfs disk{};
            row("Kernel     "+string(os.release));
            row(first("/run/profile")+"    /    "+first("/run/check"));
            if(!statvfs(".",&disk))row(to_string(disk.f_bavail*disk.f_frsize/1048576)+" MiB free    /    "+files.location().substr(0,9));
            row(first("/proc/meminfo"));
            if(hardware){button({r.x+r.w-185,r.y+r.h-66,150,39},"Boot Log",10,true);return;}
            action="Verify files";button({r.x+r.w-334,r.y+r.h-66,137,39},"Boot Log",10);
        } else if(id==4) {
            row("Restore the three desktop files from this boot archive.");
            row("Checks labwc, rc.xml and PacificNative byte for byte.");
            row("Keeps previous versions and leaves Work untouched.");
            row("Available after desktop failure or in Console mode.");
            action="Review repair";
        } else if(id==9) {
            row(installer?"Create a UEFI installer for a separate x86-64 PC.":"Create a bootable UEFI recovery stick for this VM.");
            row(installer?"Source    Nautica Setup 1.3.0 with Arch Linux":"Source    Independent LTS recovery system");
            row(installer?"Target    Blank 7 GiB virtual USB, startup option I":"Target    Blank 128 MiB guest USB, startup option 9");
            row("The writer checks the entire stick before and after.");
            action="Review USB";
        } else {
            row(hardware?"Network isolated":online?"Virtual Ethernet adapter present.":"Offline. No virtual Ethernet adapter.");
            row(hardware?"This RAM-only trial leaves interfaces unconfigured.":"Download an ISO or IMG up to 2 GiB with its SHA-256.");
            if(!hardware)row(online?"Check link, then T tests DNS and HTTPS.":"Choose D at startup for internet access.");
            if(!hardware)button({r.x+r.w-363,r.y+r.h-66,163,39},"Download image",'i',online);
            action="Check link";
        }
        if(!notice.empty())text(a,r.y+r.h-92,notice,15,true,ink,false,r.w-50);
        button({r.x+r.w-185,r.y+r.h-66,150,39},action,id==1?Check:Confirm,id!=3 || !online || hardware);
    }
    void draw() {
        hits.clear();background();
        for(auto &w:windows){
            auto r=w.r;int id=w.id;
            bool active=id==windows.back().id;
            box({r.x+6,r.y+7,r.w,r.h},ink,ink,13,2.8);box(r,paper,ink,13,2.8);
            target(r,Raise,id);
            if(!active)for(int y=10;y<=32;y+=5)line(r.x+77,r.y+y,r.x+r.w-23,r.y+y,0xd6d2c1,1);
            line(r.x,r.y+42,r.x+r.w,r.y+42,ink,2.3);
            int mid=r.x+r.w/2;
            box({mid-98,r.y+5,196,32},paper,-1,1);
            text(mid,r.y+28,names[id],17,true,ink,true);
            target({r.x,r.y,r.w,43},Raise,id,1);
            for(int i:{0,1}){
                int X=r.x+23+i*27;
                Rect hit{X-12,r.y+9,24,24};
                dot(X,r.y+21,9,active?(i?gold:peach):cream);
                if(hit.has(x,y)){
                    if(!i){line(X-3,r.y+18,X+3,r.y+24);line(X-3,r.y+24,X+3,r.y+18);}
                    else box({X-4,r.y+17,8,8},-1,ink,1,1.5);
                }
                target(hit,i?Zoom:Close,id);
            }
            if(!active){auto saved=hits.size();panel(w);hits.resize(saved);}else panel(w);
            int X=r.x+r.w,Y=r.y+r.h;
            for(int i:{13,19,25})line(X-i,Y-6,X-6,Y-i);
            target({X-31,Y-31,31,31},Grip,id);
        }
        if(modal){
            hits.clear();
            color(ink,.22);cairo_paint(c);
            box({390,314,512,198},ink,ink,11);box({384,308,512,198},paper,ink,11,2.6);
            string title=modal==SignOut?(kit?"Leave Desk":"Sign out"):names[modal];
            text(640,340,title,19,true,ink,true);line(384,354,896,354);
            text(640,389,modal==4?"Restore changed desktop files on the guest disk?":modal==9?(installer?"Write Setup 1.3.0 to the empty 7 GiB stick?":"Write LTS recovery to the blank guest USB?"):"Save your work before continuing.",16,true,ink,true);
            text(640,415,modal==9?"U to write the empty QEMU device or Escape to cancel.":modal==4?"R to repair or Escape to cancel.":"Press Escape to cancel.",15,false,ink,true);
            button({523,442,125,38},"Cancel",Cancel);
            button({662,442,206,38},modal==9?"Create USB":modal==4?"Repair files":title,Confirm,true);
        }
        cairo_save(c);cairo_translate(c,x,y);
        shape({0,0,0,25,6,19,11,30,16,28,11,17,20,17},paper,ink,2.3);
        cairo_restore(c);cairo_surface_flush(surface);
    }
    void task(Op op){
        if(hardware && op==Op::check){
            if(kit){
                open(1);
                fileCheck=verify_kit()?"Passed   /   Checksums match":"File check failed";
            }
            return;
        }
        notice="Working...";draw();link.present();
        notice=link.job(op);down=false;drag={};
    }
    void act(int a,int index=0) {
        if(a==Cancel){modal=0;return;}
        if(a==Confirm && modal) {
            int id=modal;modal=0;
            if(id==SignOut)leave='q';
            if(id==8){sync();ofstream("/run/power")<<"P";pause();}
            if(id==4 || id==9)task(id==4?Op::repair:Op::usb);
            return;
        }
        if(modal)return;
        if(a>=0 && a<=10){open(a);return;}
        if(a=='i' && !hardware){leave='i';return;}
        if(a==Arch && repair){leave='a';return;}
        if(a==Plain){leave='t';return;}
        if(a==SignOut){modal=SignOut;return;}
        if(windows.empty())return;
        auto &w=windows.back();
        if(a==Close){windows.pop_back();notice.clear();return;}
        if(a==Zoom){
            if(w.restore.w){w.r=w.restore;w.restore={};}
            else {w.restore=w.r;w.r={22,53,1230,631};}
            return;
        }
        if(a==Confirm){if(w.id==3)leave='3';else modal=w.id;return;}
        if(a==Check){task(Op::check);return;}
        if(a==Memory && kit){open(1);ramCheck=memory_test();return;}
        if(a==PageUp || a==PageDown){logOffset+=a==PageUp?-9:9;return;}
        if(w.id!=2)return;
        if(a==Row){files.selected=index;return;}
        if(a==Open || a==13 || a==10 || a==Right){
            if(files.selected>=files.items.size())return;
            if(!files.items[files.selected].folder){leave=Open;return;}
            files.action(13);return;
        }
        if(a=='n'||a=='r'||a=='f')leave=a;
        else files.action(a);
    }
    void mouse(Message m) {
        x=clamp(x+m.x,0,deskWidth-1);y=clamp(y+m.y,0,deskHeight-1);
        auto hit=[&]()->Hit{for(auto it=hits.rbegin();it!=hits.rend();it++)if(it->r.has(x,y))return *it;return {{},-1,-1,0};};
        if(!down && m.buttons) {
            drag=hit();x0=x;y0=y;
            if(drag.which>=0 && (windows.empty() || windows.back().id!=drag.which))open(drag.which);
            if(!windows.empty())original=windows.back().r;
        }
        if(!windows.empty() && (down || m.buttons) && (drag.action==Grip || (drag.action==Raise && drag.index))) {
            auto &w=windows.back();auto &r=w.r;
            if(drag.action==Grip){
                r.w=clamp(original.w+x-x0,w.id==2?658:w.id==0?626:575,1266-r.x);
                r.h=clamp(original.h+y-y0,w.id==0?386:359,690-r.y);
            } else {
                r.x=clamp(original.x+x-x0,6,1266-r.w);r.y=clamp(original.y+y-y0,45,690-r.h);
            }
            if(x!=x0 || y!=y0)w.restore={};
        }
        if(down && !m.buttons && drag.action>=0 && drag.r.has(x,y) && drag.action!=Raise && drag.action!=Grip)
            act(drag.action,drag.index);
        down=m.buttons;
        if(!modal && !down && m.wheel && !windows.empty()){
            if(windows.back().id==10)logOffset-=m.wheel*3;
            if(windows.back().id==2)files.action(m.wheel>0?Up:Down);
        }
    }
    void keyboard(int k){
        if(k<0){leave='q';return;}
        if(modal){
            if((modal==8 && k=='p') || (modal==9 && k=='u') || (modal==4 && k=='r'))act(Confirm);
            else if(k==27 || k=='q' || k=='n')act(Cancel);
            return;
        }
        if(k==13 && !windows.empty() && (windows.back().id==4 || windows.back().id==9)){act(Confirm);return;}
        if(k==27 && down && !windows.empty()){windows.back().r=original;drag={};down=false;return;}
        if(k>='1' && k<='9'){open(k-'0');return;}
        if(k=='q'||k==27){if(windows.empty() || windows.back().id==0)leave='q';else act(Close);return;}
        if(k=='t'){leave='t';return;}
        if(!windows.empty() && windows.back().id==2){act(k);return;}
        if(k=='a' && repair)leave='a';
        if(k=='s')leave='s';
        if(k=='d')open(10);
        if(k=='i' && !hardware)leave='i';
        if(k==PageUp || k==PageDown)act(k);
        if(k=='m' && kit)act(Memory);
        if(k=='v')task(Op::check);
    }
    int loop() {
        leave=0;down=false;drag={};
        Raw raw;
        draw();
        if(link.request(Op::open,Op::ready)<0)return 't';
        while(!leave){
            pollfd p[]={{link.fd,POLLIN,0},{0,POLLIN,0}};
            if(link.wait(p,30000)<0)break;
            if(p[0].revents) {
                for(int n=0;n<32;n++) {
                    auto m=link.receive();
                    if(m.op==Op::text)return 't';
                    if(m.op==Op::reset){down=false;drag={};}
                    if(m.op==Op::move)mouse(m);
                    if(leave || poll(p,1,0)<=0)break;
                }
            }
            if(!leave && p[1].revents)keyboard(stroke());
            if(!windows.empty() && windows.back().id==2 && !down)peek();
            if(!leave){draw();if(!link.present())return 't';}
        }
        link.request(Op::close,Op::done);
        return leave?leave:'t';
    }
    int select(){
        for(;;){
            int k=loop();
            if(k==Open)files.action(13);
            else if(k=='n'||k=='f'||k=='r'){
                string name=ask_name(k);
                if(!name.empty())files.action(k,name);
            } else return k;
            peek();
        }
    }
};
