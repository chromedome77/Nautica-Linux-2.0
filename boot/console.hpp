// Route the physical keyboards into one virtual keyboard. Discard shortcuts before the VT sees Delete.
#include <sys/inotify.h>
#include <bitset>
#include "desk_wire.hpp"
#include <linux/uinput.h>
#include <linux/input.h>
#include <linux/vt.h>
#include <linux/kd.h>
#include <sys/ioctl.h>
#include <security/pam_misc.h>
#include <termios.h>
#include <poll.h>
#include <array>
#include <chrono>
#include "display.hpp"

constexpr int screen=10;
static int tty(int vt) {
    return open(("/dev/tty"+to_string(vt)).c_str(),O_RDWR|O_NOCTTY|O_CLOEXEC);
}
static bool activate(int vt) {
    int fd=tty(vt);
    if (fd<0) return false;
    bool ok=ioctl(fd,VT_ACTIVATE,vt)==0;
    close(fd);
    return ok;
}
static int current_vt() {
    int fd=tty(0);
    vt_stat state{};
    if(fd>=0) { ioctl(fd,VT_GETSTATE,&state); close(fd); }
    return state.v_active;
}
#ifdef NAUTICA_HARDWARE
static int input_device(bool power,int bus=BUS_I8042) {
    for(int i=0;i<32;i++) {
        int fd=open(("/dev/input/event"+to_string(i)).c_str(),O_RDONLY|O_NONBLOCK|O_CLOEXEC);
        if(fd<0) continue;
        input_id id{};
        array<unsigned char,KEY_CNT/8> keys{};
        int k=power?KEY_POWER:KEY_A;
        if(!ioctl(fd,EVIOCGID,&id) && (power?id.bustype==BUS_HOST:id.bustype==bus)
            && ioctl(fd,EVIOCGBIT(EV_KEY,keys.size()),keys.data())>0 && keys[k/8]&(1<<(k%8))) return fd;
        close(fd);
    }
    return -1;
}

#endif
struct Chord {
    int source=-1;
    bool mouse=false,power=false,left=false,right=false,del=false,dropped=false;
    unsigned digits=0;
    Message pointer{Op::move};
    bitset<KEY_MICMUTE+1> pressed;
    static inline int out=-1;
    static inline int holders[KEY_MICMUTE+1]{};
    static void setup() {
        out=open("/dev/uinput",O_WRONLY|O_CLOEXEC);
        if(out<0) return;
        uinput_setup setup{};
        setup.id.bustype=BUS_VIRTUAL;
        strcpy(setup.name,"Nautica Console Keyboard");
        check(!ioctl(out,UI_SET_EVBIT,EV_KEY),"keyboard");
        for(int k=KEY_ESC;k<=KEY_MICMUTE;k++)
            check(!ioctl(out,UI_SET_KEYBIT,k),"keyboard layout");
        check(!ioctl(out,UI_DEV_SETUP,&setup) && !ioctl(out,UI_DEV_CREATE),"console keyboard");

    }
    int route(input_event e) {
        if(out<0) return 0;
        if(e.type!=EV_KEY || e.code>KEY_MICMUTE) return 0;
        if(e.code==KEY_LEFTSHIFT) left=e.value;
        if(e.code==KEY_RIGHTSHIFT) right=e.value;
        if(e.code==KEY_DELETE) {
            if(e.value==1) del=left||right;
            if(del) {
                if(!e.value) del=false;
                return 0;
            }
        }
        if(e.code>=KEY_1 && e.code<=KEY_0) {
            unsigned bit=1U<<(e.code-KEY_1);
            if(del && (left||right) && e.value==1) {
                digits|=bit;
                return e.code-KEY_1+1;
            }
            if(digits&bit) {
                if(!e.value) digits&=~bit;
                return 0;
            }
        }
        if(e.value==1) {
            if(pressed[e.code])return 0;
            pressed.set(e.code);
            if(holders[e.code]++)return 0;
        } else if(e.value==0) {
            if(!pressed[e.code])return 0;
            pressed.reset(e.code);
            if(--holders[e.code])return 0;
        } else if(!pressed[e.code])return 0;
        input_event pair[2]={e,{}};
        check(write(out,pair,sizeof pair)==sizeof pair,"deliver VM input");
        return 0;
    }
    void reset() {
        left=right=del=false;digits=0;
        for(int i=1;i<=KEY_MICMUTE;i++) if(pressed[i])route({{},EV_KEY,(unsigned short)i,0});
        pointer={Op::move};
    }
    void discover(int index) {
        if(source>=0)return;
        int fd=open(("/dev/input/event"+to_string(index)).c_str(),O_RDONLY|O_NONBLOCK|O_CLOEXEC);
        if(fd<0)return;
        input_id id{};
        array<unsigned char,KEY_CNT/8> keys{};
        unsigned long rel=0;
        auto has=[&](int n){return (keys[n/8]>>(n%8))&1;};
        if(!ioctl(fd,EVIOCGID,&id) && ioctl(fd,EVIOCGBIT(EV_KEY,keys.size()),keys.data())>0) {
            power=id.bustype==BUS_HOST && has(KEY_POWER);
            bool keyboard=false;
            if(id.bustype==BUS_I8042 || id.bustype==BUS_USB || id.bustype==BUS_BLUETOOTH) {
                keyboard=has(KEY_A) && has(KEY_ENTER) && out>=0 && !ioctl(fd,EVIOCGRAB,1);
                mouse=has(BTN_LEFT) && ioctl(fd,EVIOCGBIT(EV_REL,sizeof rel),&rel)>0 && (rel&3)==3;
            }
            if(power || keyboard || mouse) {
                if(keyboard && id.bustype==BUS_USB)puts("KEYBOARD USB");
                printf("INPUT %d %s%s%s\n",id.bustype,power?"power":"",keyboard?"keyboard":"",mouse?"mouse":"");
                source=fd;return;
            }
        }
        close(fd);
    }
    template<class Send> int event(input_event e,Send send) {
        if(power)return (e.type==EV_KEY && e.code==KEY_POWER && e.value==1)?-1:0;
        if(e.type==EV_SYN && e.code==SYN_DROPPED) {
            reset();dropped=true;
            if(mouse)send(Message{Op::reset});
        }
        if(dropped){if(e.type==EV_SYN && e.code==SYN_REPORT)dropped=false;return 0;}
        if(mouse) {
            if(e.type==EV_REL) {
                int v=clamp(e.value,-2048,2048);
                if(e.code==REL_X)pointer.x+=v;
                if(e.code==REL_Y)pointer.y+=v;
                if(e.code==REL_WHEEL)pointer.wheel+=v;
            }
            if(e.type==EV_KEY && e.code==BTN_LEFT)pointer.buttons=e.value==1;
            if(e.type==EV_SYN && e.code==SYN_REPORT) {
                send(pointer);
                pointer.x=pointer.y=pointer.wheel=0;
            }
        }
        return route(e);
    }
};

static void appearance(int vt) {
    int fd=tty(vt);
    if(fd<0) return;
    for (auto path:{"/etc/nautica.psfu","/etc/console.psfu"}) {
        if(access(path,R_OK)) continue;
        pid_t font=spawn({"/usr/bin/setfont","-C","/dev/tty"+to_string(vt),path});
        int status;
        if(waitpid(font,&status,0)==font && !status) break;
    }
    dprintf(fd,"%s",line("/etc/console.palette").c_str());
    close(fd);
}

struct Boot {
    Display display;
    bool graphics=access("/etc/nautica/1",R_OK)==0;
    int fd=tty(screen);
    bool plain=line("/proc/cmdline").find("nautica.boot=plain")!=string::npos;
    bool startup=false;
    const char *titles[6]={"Linux kernel","Memory filesystems","Display and input drivers","System image check","Console shortcuts","Login"};
    void step(int n) {
        if(startup)titles[3]="RAM-only environment";
        printf("STAGE %d %s\n",n,titles[n-1]);
        if (fd<0) return;
        if(!plain && graphics){
            if(display.draw(fd,n)){
                printf("KMS %d\n",n);
                if(!startup)usleep(165000);
                return;
            }
            if(n>=3)graphics=false;
        }
        int w=36;
        string bar(w*n/6,'=');
        bar+=string(w-bar.size(),'-');
        if(n==1 || n==3) dprintf(fd,"\033[?25l\033[H\033[2J");
        dprintf(fd,"\033[4;7H\033[1;36mNAUTICA OS\033[0m    %s\033[6;7H\033[1;34m[%s]\033[0m  %d%%",plain?"": "SYSTEM START",bar.c_str(),100*n/6);
        for (int i=0;i<n;i++)
            dprintf(fd,"\033[%d;%dH\033[1;32m+\033[0m %s",9+i,i>0 && i<4?11:7,titles[i]);
        if (!plain && !startup) {
            for (int j=0;j<5;j++) {
                string wave="    .-~-.    .-~-.    .-~-.    .-~-.    .-~-.    .-~-.    ";
                dprintf(fd,"\033[2;7H\033[1;36m%s\033[0m",wave.substr((n*5+j)%9,36).c_str());
                usleep(27000);
            }
        }
        if (n==6) dprintf(fd,startup?"\033[19;1H\033[?25h":"\033[17;7HShift + Delete + 1-9   Console     0   Return\033[19;1H\033[?25h");
    }
    ~Boot(){if(fd>=0) close(fd);}
};

static void claim_terminal(int vt) {
    check(setsid()>=0,"setsid");
    int fd=tty(vt);
    check(fd>=0 && !ioctl(fd,TIOCSCTTY,0),"controlling tty");
    for (int i=0;i<=2;i++) check(dup2(fd,i)==i,"stdio");
    close(fd);
    ioctl(0,KDSKBMODE,K_UNICODE);
    setenv("TERM","linux",1);
}
#ifndef NAUTICA_RAM_DESK
#include "signin.hpp"
static void authenticate(int vt,int logfd,Display &display,bool fresh=false) {
    claim_terminal(vt);
    bool graphical=vt==screen && (display.card>=0 || fresh) && display.draw(0,7);
    if(!graphical)ioctl(0,KDSETMODE,KD_TEXT);
    if (vt!=screen) printf("\033[H\033[2J  Nautica OS    Console %d    Shift + Delete + 0 to return\n",vt);
    termios mode{};
    check(!tcgetattr(0,&mode),"terminal");
    mode.c_lflag|=ECHO|ICANON|ISIG;
    check(!tcsetattr(0,TCSAFLUSH,&mode),"reset tty");
    int frame=7;
    for (;;) {
        dprintf(logfd,"LOGIN %d\n",vt);
        printf("  %s   /   nautica\n  ",vt==screen?"Sign in":"Diagnostic shell");
        pam_handle_t *handle=nullptr;
        SignIn login(display,graphical);
        login.frame=frame;
        pam_conv conv=graphical ? pam_conv{SignIn::converse,&login}:pam_conv{misc_conv,nullptr};
        int rc=pam_start("nautica","nautica",&conv,&handle);
        if (rc==PAM_SUCCESS) rc=pam_authenticate(handle,PAM_DISALLOW_NULL_AUTHTOK);
        if (rc==PAM_SUCCESS) rc=pam_acct_mgmt(handle,0);
        if (handle) pam_end(handle,rc);
        if (rc==PAM_SUCCESS) break;
        dprintf(logfd,"REFUSED %d rc=%d\n",vt,rc);
        if(graphical) graphical=display.draw(0,frame=8);
        if(!graphical)puts("\n  Login failed. Try again.");
        sleep(1);
        tcflush(0,TCIFLUSH);
    }
    if(graphical) {
        printf("\033[H\033[2J\033[?25h");
        display.release();
        ioctl(0,KDSETMODE,KD_TEXT);
    }
    dprintf(logfd,"SIGNED IN %d\n",vt);
}
#endif
