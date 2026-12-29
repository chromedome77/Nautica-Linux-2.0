// Read only the active console for text. Pointer devices are held just for the PAM prompt.
struct SignIn {
    Display &display;
    int x=641,y=569;
    bool pressed=false;
    struct Pointer {input_absinfo ax{},ay{};};
    array<Pointer,33> devices{};
    array<pollfd,33> fds{};
    size_t count=1;
    vector<uint32_t> background,canvas;

    explicit SignIn(Display &d,bool active):display(d) {
        if(!active)return;
        background.resize(deskWidth*deskHeight);
        fds[0]={0,POLLIN,0};
        for(int i=0;i<32;i++){
            int fd=open(("/dev/input/event"+to_string(i)).c_str(),O_RDONLY|O_NONBLOCK|O_CLOEXEC);
            if(fd<0)continue;
            array<unsigned char,KEY_CNT/8> bits{};
            if(ioctl(fd,EVIOCGBIT(EV_KEY,bits.size()),bits.data())<=0 ||
               !(bits[BTN_LEFT/8]&(1<<(BTN_LEFT%8))) || (bits[KEY_A/8]&(1<<(KEY_A%8)))){
                close(fd);continue;
            }
            auto &p=devices[count];
            if(ioctl(fd,EVIOCGABS(ABS_X),&p.ax)<0 || ioctl(fd,EVIOCGABS(ABS_Y),&p.ay)<0)p={};
            fds[count++]={fd,POLLIN,0};
        }
    }
    ~SignIn(){for(size_t i=1;i<count;i++)if(fds[i].fd>=0)close(fds[i].fd);}
    bool over()const{return x>=771 && x<817 && y>=458 && y<498;}
    void paint(int n){
        canvas=background;
        auto dot=[&](int a,int b,uint32_t c){
            if(unsigned(a)<deskWidth && unsigned(b)<deskHeight)canvas[b*deskWidth+a]=0xff000000|c;
        };
        if(n){
            for(int j=460;j<496;j++)for(int i=469;i<756;i++)dot(i,j,0x10243e);
            for(int i=0;i<min(n,20);i++)for(int a=-4;a<=4;a++)for(int b=-4;b<=4;b++)
                if(a*a+b*b<=16)dot(481+14*i+a,478+b,0xffffff);
        }
        for(int j=468;j<488;j++)for(int i=0;i<2;i++)dot(473+14*min(n,20)+i,j,0x70caff);
        if(over())for(int j=458;j<498;j++)for(int i=771;i<817;i++)
            if((canvas[j*deskWidth+i]&0xffffff)==0x176cde)dot(i,j,pressed?0x0b52ab:0x348cff);
        static constexpr const char *arrow[]={
            "X","XX","XOX","XOOX","XOOOX","XOOOOX","XOOOOOX","XOOOOOOX","XOOOOOOOX",
            "XOOOOOOOOX","XOOOOOOOOOX","XOOOOOOOOOOX","XOOOOOOXXXXX","XOOXXOOX",
            "XOX XOOX","XX   XOOX","X    XOOX","      XX"};
        for(int j=0;j<int(size(arrow));j++)for(int i=0;arrow[j][i];i++)
            if(arrow[j][i]!=' ')dot(x+i,y+j,arrow[j][i]=='X'?0x050812:0xffffff);
        display.present(canvas.data());
        if(drmModeDirtyFB(display.card,display.fb,nullptr,0))
            drmModeSetCrtc(display.card,display.crtc,display.fb,0,0,&display.output,1,&display.mode);
    }
    bool pointer(size_t index,const input_event &e){
        auto &p=devices[index];
        auto project=[](input_absinfo axis,int v,int pixels,int area,int length){
            if(axis.maximum<=axis.minimum)return length/2;
            int64_t pos=(int64_t(v)-axis.minimum)*(pixels-1)/(int64_t(axis.maximum)-axis.minimum);
            return int((pos-(pixels-area)/2)*length/area);
        };
        if(e.type==EV_ABS){
            if(e.code==ABS_X)x=project(p.ax,e.value,display.buffer.width,display.w,deskWidth);
            if(e.code==ABS_Y)y=project(p.ay,e.value,display.buffer.height,display.h,deskHeight);
        }
        if(e.type==EV_REL){
            if(e.code==REL_X)x+=clamp(e.value,-deskWidth,deskWidth);
            if(e.code==REL_Y)y+=clamp(e.value,-deskHeight,deskHeight);
        }
        x=clamp(x,0,deskWidth-1);y=clamp(y,0,deskHeight-1);
        if(e.type==EV_KEY && e.code==BTN_LEFT){
            bool click=!e.value && pressed && over();
            pressed=e.value==1 && over();
            return click;
        }
        return false;
    }
    bool prompt(char *text,int frame){
        if(!ifstream("/etc/nautica/"+to_string(frame),ios::binary).read(reinterpret_cast<char*>(background.data()),deskBytes))return false;
        int n=0;
        for(;;){
            if(n && frame==8) {
                if(!ifstream("/etc/nautica/7",ios::binary).read(reinterpret_cast<char*>(background.data()),deskBytes))return false;
                frame=7;
            }
            paint(n);
            if(poll(fds.data(),count,-1)<0){if(errno==EINTR)continue;return false;}
            if(fds[0].revents){
                unsigned char key=0;
                if(read(0,&key,1)!=1)return false;
                if(key=='\n' || key=='\r')return true;
                if(key==127 || key==8){if(n)text[--n]=0;}
                else if(key==21 || key==27){explicit_bzero(text,n);n=0;}
                else if(key>=32 && key<=126 && n<PAM_MAX_RESP_SIZE-1)text[n++]=key;
                explicit_bzero(&key,1);
            }
            for(size_t i=1;i<count;i++)if(fds[i].revents){
                auto &fd=fds[i];
                if(fd.revents&(POLLHUP|POLLERR|POLLNVAL)){close(fd.fd);fd.fd=-1;continue;}
                input_event e{};
                for(int j=0;j<64 && read(fd.fd,&e,sizeof e)==sizeof e;j++)
                    if(current_vt()==screen && pointer(i,e) && n)return true;
            }
        }
    }
    int frame=7;
    static int converse(int count,const pam_message **message,pam_response **answer,void *context){
        if(count!=1 || message[0]->msg_style!=PAM_PROMPT_ECHO_OFF)return PAM_CONV_ERR;
        termios old{};
        if(tcgetattr(0,&old))return PAM_CONV_ERR;
        termios mode=old;
        mode.c_lflag&=~(ECHO|ECHONL|ICANON|ISIG);
        mode.c_cc[VMIN]=1;mode.c_cc[VTIME]=0;
        if(tcsetattr(0,TCSANOW,&mode))return PAM_CONV_ERR;
        auto &self=*static_cast<SignIn*>(context);
        char text[PAM_MAX_RESP_SIZE]{};
        bool ready=self.prompt(text,self.frame);
        int restored=tcsetattr(0,TCSAFLUSH,&old);
        auto out=static_cast<pam_response*>(calloc(1,sizeof(pam_response)));
        if(ready && !restored && out)out->resp=strdup(text);
        explicit_bzero(text,sizeof text);
        if(!out || !out->resp){free(out);return PAM_CONV_ERR;}
        *answer=out;
        return PAM_SUCCESS;
    }
};
