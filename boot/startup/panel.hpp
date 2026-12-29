static int startup_text(){
    Raw raw;
    printf("\033[2J\033[H  Nautica hardware tools   /   text mode\r\n  Enter   Open Recovery Desk       B   Restart       P   Power off\r\n");
    fflush(stdout);
    for(;;){
        int k=stroke();
        if(k<0)return 1;
        if(k==13 || k==10)return openDeskCode;
        if(k=='p' || k=='b'){
            printf("  Press %c again to confirm or any other key to cancel.\r\n",k);
            fflush(stdout);
            if(stroke()==k)return k=='p'?shutdownCode:restartCode;
        }
    }
}
struct Startup:Drawing {
    Channel &link;
    Inventory info;
    static constexpr int fg=0xf5f7fc,muted=0xabb6c9,accent=0xf32f49,edge=0x303949,
        panel=0x191f29,raised=0x222a38,green=0x56dbb2,amber=0xffc16c,base=0x0d1016;
    struct Hit {Rect r;int action;};
    vector<Hit> hits;
    int tab=0,offset=0,mx=1000,my=535;
    bool clicked=false,mouse=false;
    int confirm=0;
    string ram,kit;
    static constexpr int chunk=8;
    const array<string,4> titles={"Overview","Storage","PCI devices","Diagnostics"};
    explicit Startup(Channel &channel):Drawing(channel.pixels),link(channel){info.scan();}
    void stripe(int x,int y,int w,int h,int skew,int col){
        shape({x,y,x+w,y,x+w-skew,y+h,x-skew,y+h},col,-1);
    }
    void label(int x,int y,string s,int size=16,int col=muted,int limit=0){
        text(x,y,s,size,false,col,false,limit);
    }
    void button(Rect r,int action,string title,bool main=false,bool destructive=false){
        bool hover=mouse && r.has(mx,my);
        box(r,destructive?(hover?0xd42041:0xba1937):main?(hover?0x328ffd:0x1469df):hover?0x394659:raised,main?-1:0x475368,5,1);
        text(r.x+r.w/2,r.y+r.h/2+6,title,17,true,fg,true);
        hits.push_back({r,action});
    }
    void chrome(){
        hits.clear();
        color(base);cairo_paint(c);
        box({0,0,1280,98},panel,-1,0);
        for(int i=0;i<47;i++)stripe(538+i*8,0,2,98,56,0x232b38);
        stripe(879,0,8,98,56,0x752837);stripe(894,0,3,98,56,accent);
        stripe(47,25,13,46,11,accent);stripe(59,25,13,46,-22,fg);stripe(92,25,13,46,11,accent);
        text(122,60,"NAUTICA",33,true,fg);
        line(302,30,302,68,0x465060,1);
        text(324,45,"LINUX STARTUP",18,true,fg);
        label(324,68,"1.2.0    /    "+info.release,14,muted,240);
        time_t now=time(nullptr);
        char clock[40];
        strftime(clock,sizeof clock,"%H:%M:%S",gmtime(&now));
        text(1080,51,clock,29,true,fg);
        strftime(clock,sizeof clock,"%d %b %Y    /    UTC",gmtime(&now));
        label(1080,74,clock,14);
        box({34,126,306,547},panel,edge,5,1);
        text(58,165,"STARTUP TOOLS",14,true,muted);
        for(int i=0;i<4;i++){
            Rect r{35,184+62*i,304,58};
            if(tab==i){
                box(r,0x41222f,-1,0);
                box({35,r.y,4,r.h},accent,-1,0);
            }else if(mouse && r.has(mx,my))box(r,raised,-1,0);
            text(59,r.y+35,"0"+to_string(i+1),15,true,tab==i?0xff8798:muted);
            text(104,r.y+36,titles[i],19,true,tab==i?fg:muted);
            hits.push_back({r,'1'+i});
        }
        line(57,448,317,448,edge,1);
        dot(65,486,5,green,-1);
        text(82,492,"Running in RAM",17,true,fg);
        label(58,528,"Internal disks stay unmounted.",15);
        label(58,553,"Network access is off.",15);
        button({56,602,262,46},'r',"R    Rescan hardware");
        box({362,126,884,547},panel,edge,5,1);
        stripe(392,151,6,22,7,accent);
        text(413,170,titles[tab],25,true,fg);
        line(387,194,1221,194,edge,1);
        box({0,701,1280,99},panel,-1,0);
        line(0,701,1280,701,edge,1);
        text(38,744,"1 - 4    Select a tool",17,true,fg);
        label(38,771,"Left / Right   Switch views        Up / Down   Scroll lists",15);
        button({541,724,159,52},'b',"B    Restart");
        button({716,724,181,52},'p',"P    Power off");
        button({913,724,333,52},13,"Enter    Open Recovery Desk",true);
    }
    void overview(){
        text(390,234,"PROCESSOR",14,true,muted);
        text(389,274,info.cpu.empty()?"Unknown CPU":info.cpu,26,true,fg,false,806);
        auto ramFree=Inventory::memory("MemAvailable"),total=Inventory::memory("MemTotal");
        auto measure=[&](int x,string title,string number,string caption){
            box({x,309,267,126},raised,-1,4);
            text(x+18,339,title,13,true,muted);
            text(x+18,382,number,29,true,fg,false,231);
            label(x+18,414,caption,15,muted,231);
        };
        measure(388,"CPU",to_string(info.cores)+" online","Logical processors");
        measure(671,"AVAILABLE RAM",Inventory::capacity(ramFree),"of "+Inventory::capacity(total)+" usable");
        measure(954,"STORAGE",to_string(info.drives)+(info.drives==1?" drive":" drives"),"See Storage for partitions");
        auto row=[&](int y,string name,string val){
            label(390,y,name,16);
            text(600,y,val.empty()?"Unavailable":val,16,true,fg,false,610);
        };
        row(480,"Motherboard",info.board);
        row(521,"Firmware",Inventory::value(info.bios));
        row(562,"CPU temperature",Inventory::temperature());
        row(603,"Boot mode",fs::exists("/sys/firmware/efi")?"UEFI":"Legacy");
        label(390,645,"Open Recovery Desk for the boot log, files and terminal. No code required.",15);
    }
    void list(){
        bool storage=tab==1;
        auto &data=storage?info.storage:info.devices;
        offset=clamp(offset,0,max(0,int(data.size())-chunk));
        string range=data.empty()?"No devices detected":to_string(offset+1)+" - "+to_string(min(offset+chunk,int(data.size())))+" of "+to_string(data.size());
        label(974,168,range,15);
        if(offset)button({1103,141,51,39},Up,"Up");
        if(offset+chunk<int(data.size()))button({1162,141,60,39},Down,"Dn");
        for(int j=-1;j<chunk;j++){
            if(j>=0 && offset+j>=int(data.size()))break;
            int y=264+45*j;
            if(j>=0 && j%2==0)box({386,y-26,836,42},raised,-1,3);
            Inventory::Device d=j>=0?data[offset+j]:storage?
                Inventory::Device{"DEVICE","MODEL / PARTITION","TYPE","CAPACITY"}:
                Inventory::Device{"PCI ADDRESS","CLASS","VENDOR : ID","DRIVER"};
            int col=j<0?muted:fg,sz=j<0?13:16;
            text(398,y,d.name,sz,true,col,false,162);
            label(573,y,d.model,sz,col,265);label(848,y,d.kind,sz,col,172);
            label(1034,y,d.detail,sz,j>=0 && d.detail=="Unbound"?amber:col,175);
        }
        line(388,608,1220,608,edge,1);
        label(390,644,storage?"Capacity comes from Linux. Volumes stay unmounted.":"Unbound devices have no active driver in this recovery kernel.",15);
    }
    void tests(){
        auto test=[&](int y,string name,string desc,string keyName,int keyId,string result){
            text(392,y,name,21,true,fg);
            label(392,y+34,desc,16);
            button({392,y+60,249,48},keyId,keyName);
            bool passed=result.starts_with("Passed");
            if(!result.empty())dot(672,y+84,5,passed?green:amber,-1);
            text(691,y+90,result.empty()?"Not run":result,16,true,result.empty()?muted:passed?green:amber,false,510);
        };
        test(241,"Memory spot check","Tests 32 MiB of free RAM with two alternating patterns. This is a sample of system memory.",
             "M    Test memory",'m',ram);
        line(390,386,1218,386,edge,1);
        test(435,"Recovery file check","Compares the tools loaded into RAM with SHA-256 checksums built into this image.",
             "V    Verify files",'v',kit);
        label(392,623,"This checks the loaded files for damage. It cannot authenticate the boot medium.",15);
    }
    void render(){
        chrome();
        if(tab==0)overview();
        else if(tab==3)tests();
        else list();
        if(confirm){
            hits.clear();color(0x040608,.8);cairo_paint(c);
            box({344,262,592,276},panel,edge,7);
            text(376,321,confirm=='b'?"Restart this computer?":"Power off this computer?",25,true,fg);
            label(376,369,"Anything saved only in RAM will be lost.",17);
            label(376,400,confirm=='b'?"Press B again to restart or Esc to cancel.":"Press P again to shut down or Esc to cancel.",17);
            button({376,449,205,49},27,"Esc    Cancel");
            button({692,449,211,49},confirm,confirm=='b'?"B    Restart":"P    Power off",false,true);
        }
        if(mouse)shape({mx,my,mx+1,my+23,mx+7,my+17,mx+12,my+26,mx+17,my+23,mx+12,my+15,mx+21,my+15},fg,base,1.5);
        cairo_surface_flush(surface);
    }
    int loop(){
        Raw raw;
        render();
        if(link.request(Op::open,Op::ready)<0)return startup_text();
        int result=1;
        for(;;){
            pollfd f[]={{link.fd,POLLIN,0},{0,POLLIN,0}};
            if(poll(f,2,1000)<0)break;
            int k=0;
            if(!f[0].revents && !f[1].revents && tab<3)info.scan();
            if(f[0].revents){
                auto m=link.receive();
                if(m.op==Op::text)break;
                if(m.op==Op::reset)clicked=mouse=false;
                if(m.op==Op::move){
                    mouse=true;mx=clamp(mx+m.x,0,1279);my=clamp(my+m.y,0,799);
                    if(!clicked && m.buttons)for(auto &hit:hits)if(hit.r.has(mx,my)){k=hit.action;break;}
                    clicked=m.buttons;
                    if(m.wheel && !confirm)offset-=3*m.wheel;
                }
            }
            if(f[1].revents){k=stroke();mouse=false;if(k<0)break;}
            if(k>='A' && k<='Z')k=tolower(k);
            if(confirm){
                if(k==confirm){result=k=='p'?shutdownCode:restartCode;break;}
                if(k==27 || k=='n')confirm=false;
            } else if(k==13 || k==10){result=openDeskCode;break;}
            else if(k=='p' || k=='b')confirm=k;
            else if(k=='r'){info.scan();offset=0;}
            else if(k==Left || k==Right || k==9 || (k>='1' && k<='4')){
                tab=(k>='1' && k<='4')?k-'1':(tab+(k==Left?3:1))%4;
                offset=0;
                info.scan();
            } else if(k==Down || k==Up || k==PageDown || k==PageUp)
                offset+=k==Down?1:k==Up?-1:k==PageDown?chunk:-chunk;
            else if(k=='m' || k=='v'){
                tab=3;
                string &s=k=='m'?ram:kit;
                s="Checking...";render();link.tell(Op::paint);
                s=k=='m'?memory_test():verify_kit()?"Passed   /   Checksums match":"File check failed";
            }
            render();
            if(!link.tell(Op::paint))break;
        }
        if(link.fd>=0)link.request(Op::close,Op::done);
        return result;
    }
};
