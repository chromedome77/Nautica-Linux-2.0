// Linux PTY and libvterm ABI. Only the trusted Swift UI receives a master.
// The host never interprets a path or a command supplied by the desktop.
#include "Bridge.h"
#include <vterm.h>
#include <xkbcommon/xkbcommon-keysyms.h>
#include <sys/ioctl.h>
#include <sys/socket.h>
#include <sys/un.h>
#include <errno.h>
#include <fcntl.h>
#include <poll.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>

extern void input(int type, int a, int b);
static int request=-1, desktop_request, master=-1, rows=30, cols=100;
static VTerm *term;
static VTermScreen *screen;
static int visible, alternate, offset;
enum { HISTORY=2000 };
static struct { int cols; VTermScreenCell *cells; } lines[HISTORY];
static int head, count;
static char queue[131072];
static size_t pending;

static int push(int n, const VTermScreenCell *cells, void *user) {
    VTermScreenCell *copy=malloc(n*sizeof(*copy));
    if (!copy) return 0;
    memcpy(copy,cells,n*sizeof(*copy));
    free(lines[head].cells);
    lines[head].cells=copy; lines[head].cols=n;
    head=(head+1)%HISTORY;
    if (count<HISTORY) ++count;
    if (offset && offset<count) ++offset;
    return 1;
}
static int pop(int n, VTermScreenCell *cells, void *user) {
    if (!count) return 0;
    head=(head+HISTORY-1)%HISTORY;
    --count;
    if (offset>count) offset=count;
    int used=lines[head].cols<n ? lines[head].cols:n;
    memcpy(cells,lines[head].cells,used*sizeof(*cells));
    for (int i=used;i<n;i++) cells[i]=(VTermScreenCell){.width=1,
        .fg.type=VTERM_COLOR_DEFAULT_FG,.bg.type=VTERM_COLOR_DEFAULT_BG};
    free(lines[head].cells); lines[head].cells=NULL;
    return 1;
}
static int clear_history(void *user) {
    for (int i=0;i<HISTORY;i++) {free(lines[i].cells); lines[i].cells=NULL;}
    head=count=offset=0;
    return 1;
}
static int property(VTermProp prop, VTermValue *value, void *user) {
    if (prop==VTERM_PROP_CURSORVISIBLE) visible=value->boolean;
    if (prop==VTERM_PROP_ALTSCREEN) {alternate=value->boolean;offset=0;}
    return 1;
}
static void output(const char *bytes, size_t len, void *user) {
    if (len>sizeof(queue)-pending) return;
    memcpy(queue+pending,bytes,len);
    pending+=len;
}
static int query(int code,VTermStringFragment frag,void *user) {
    if (!frag.initial || !frag.final || frag.len!=1 || *frag.str!='?') return 0;
    if (code!=10 && code!=11) return 0;
    const char *reply=code==10 ? "\033]10;rgb:e4e4/e9e9/f3f3\033\\" : "\033]11;rgb:1010/1414/1d1d\033\\";
    output(reply,strlen(reply),NULL);
    return 1;
}
static const VTermScreenCallbacks callbacks={.settermprop=property,.sb_pushline=push,.sb_popline=pop,.sb_clear=clear_history};
static const VTermStateFallbacks fallbacks={.osc=query};

int terminal_running(void) {return master>=0;}
void terminal_close(void) {
    if (request>=0 && !desktop_request) {close(request); request=-1;}
    if (master>=0) close(master);
    master=-1;
    if (term) vterm_free(term);
    screen=NULL;term=NULL;
    pending=alternate=0;
    clear_history(NULL);
}
int terminal_request(int desktop) {
    if (request>=0 || (!desktop && master>=0)) return 0;
    int fd=socket(AF_UNIX,SOCK_SEQPACKET|SOCK_CLOEXEC|SOCK_NONBLOCK,0);
    struct sockaddr_un address={.sun_family=AF_UNIX,.sun_path="/run/console/control"};
    if (fd<0) return 0;
    if (connect(fd,(struct sockaddr *)&address,sizeof address) || send(fd,desktop?"gnome":"shell",5,MSG_NOSIGNAL)!=5) {
        close(fd);return 0;
    }
    request=fd;
    desktop_request=desktop;
    return 1;
}
void terminal_size(int r,int c) {
    if (r<2 || r>200 || c<4 || c>480) return;
    if (r==rows && c==cols) return;
    rows=r; cols=c;
    if (term) {
        vterm_set_size(term,rows,cols);
        ioctl(master,TIOCSWINSZ,&(struct winsize){.ws_row=rows,.ws_col=cols});
    }
}
static void reply(void) {
    char data[16]={0};
    struct iovec vec={data,sizeof(data)-1};
    union { struct cmsghdr header; char bytes[CMSG_SPACE(sizeof(int))]; } control;
    struct msghdr msg={.msg_iov=&vec,.msg_iovlen=1,.msg_control=&control,.msg_controllen=sizeof(control)};
    ssize_t n=recvmsg(request,&msg,MSG_CMSG_CLOEXEC);
    close(request);request=-1;
    struct cmsghdr *h=n>0 ? CMSG_FIRSTHDR(&msg):NULL;
    if (h && h->cmsg_level==SOL_SOCKET && h->cmsg_type==SCM_RIGHTS && h->cmsg_len==CMSG_LEN(sizeof(int))) {
        int fd;
        memcpy(&fd,CMSG_DATA(h),sizeof fd);
        if (!desktop_request && !strcmp(data,"pty") && isatty(fd) && fcntl(fd,F_SETFL,O_NONBLOCK)==0) {
            master=fd; visible=1;
            term=vterm_new(rows,cols);
            vterm_set_utf8(term,1);
            screen=vterm_obtain_screen(term);
            vterm_screen_enable_altscreen(screen,1);
            vterm_screen_set_callbacks(screen,&callbacks,NULL);
            vterm_screen_set_unrecognised_fallbacks(screen,&fallbacks,NULL);
            vterm_screen_reset(screen,1);
            vterm_output_set_callback(term,output,NULL);
            ioctl(master,TIOCSWINSZ,&(struct winsize){.ws_row=rows,.ws_col=cols});
            input(20,0,1);
            return;
        }
        close(fd);
    }
    input(20,desktop_request,!strcmp(data,"started") ? 1:!strcmp(data,"running") ? 2:0);
}
void terminal_watch(struct pollfd *fds) {
    fds[0]=(struct pollfd){.fd=request,.events=POLLIN};
    fds[1]=(struct pollfd){.fd=master,.events=POLLIN|(pending ? POLLOUT:0)};
}
void terminal_dispatch(struct pollfd *fds) {
    if (request>=0 && fds[0].fd==request && fds[0].revents) reply();
    if (master<0 || fds[1].fd!=master || !fds[1].revents) return;
    if (pending && (fds[1].revents&POLLOUT)) {
        ssize_t n=write(master,queue,pending);
        if (n>0) {pending-=n; memmove(queue,queue+n,pending);}
    }
    if (fds[1].revents & (POLLIN|POLLHUP|POLLERR)) {
        // Bound the work between frames even for a continuous output stream.
        char bytes[16384];
        for (int i=0;i<4;i++) {
            ssize_t n=read(master,bytes,sizeof bytes);
            if (n>0) {vterm_input_write(term,bytes,n);dirty();continue;}
            if (n<0 && (errno==EAGAIN || errno==EINTR)) break;
            close(master);master=-1;
            input(20,0,3);
            break;
        }
        if (screen) vterm_screen_flush_damage(screen);
    }
}
int terminal_history(void) {return alternate ? 0:count;}
int terminal_scroll(int change) {
    offset+=change;
    if (offset<0) offset=0;
    if (offset>terminal_history()) offset=terminal_history();
    return offset;
}
int terminal_cursor(void) {
    if (!term || !visible || master<0 || offset) return -1;
    VTermPos pos;
    vterm_state_get_cursorpos(vterm_obtain_state(term),&pos);
    return pos.row*cols+pos.col;
}
static int rgb(VTermColor c) {
    if (VTERM_COLOR_IS_DEFAULT_FG(&c)) return 0xe4e9f3;
    if (VTERM_COLOR_IS_DEFAULT_BG(&c)) return 0x10141d;
    if (VTERM_COLOR_IS_INDEXED(&c) && c.indexed.idx<16) {
        static const int palette[]={0x262b36,0xff777c,0x82dfa5,0xfbd186,0x7db5ff,0xcd9afc,0x63d9e3,0xd1d6e3,
                                    0x818ba2,0xff9798,0x9ff1bd,0xffdf97,0x94caff,0xdfb2ff,0x89f1fc,0xffffff};
        return palette[c.indexed.idx];
    }
    vterm_screen_convert_color_to_rgb(screen,&c);
    return c.rgb.red<<16 | c.rgb.green<<8 | c.rgb.blue;
}
TerminalCell terminal_cell(int row,int col) {
    TerminalCell result={.background=0x10141d,.width=1};
    if (!screen || row<0 || row>=rows || col<0 || col>=cols) return result;
    VTermScreenCell cell={0};
    if (row<offset) {
        int i=(head+HISTORY+row-offset)%HISTORY;
        if (col>=lines[i].cols || !lines[i].cells) return result;
        cell=lines[i].cells[col];
    } else if (!vterm_screen_get_cell(screen,(VTermPos){row-offset,col},&cell)) return result;
    if (!cell.attrs.conceal && cell.chars[0]!=UINT32_MAX) memcpy(result.chars,cell.chars,sizeof result.chars);
    result.foreground=rgb(cell.attrs.reverse ? cell.bg:cell.fg);
    result.background=rgb(cell.attrs.reverse ? cell.fg:cell.bg);
    result.bold=cell.attrs.bold;result.underline=cell.attrs.underline;
    result.width=cell.width;
    return result;
}
int terminal_paste(const char *text) {
    if (!term || master<0 || strlen(text)+16>sizeof(queue)-pending) return 0;
    offset=0;
    vterm_keyboard_start_paste(term);
    output(text,strlen(text),NULL);
    vterm_keyboard_end_paste(term);
    return 1;
}
void terminal_key(uint32_t sym,uint32_t scalar,int mods) {
    if (!term || master<0) return;
    VTermKey key=VTERM_KEY_NONE;
    switch(sym) {
        case XKB_KEY_Return:case XKB_KEY_KP_Enter:key=VTERM_KEY_ENTER;break;
        case XKB_KEY_Escape:key=VTERM_KEY_ESCAPE;break;
        case XKB_KEY_BackSpace:key=VTERM_KEY_BACKSPACE;break;
        case XKB_KEY_ISO_Left_Tab:case XKB_KEY_Tab:key=VTERM_KEY_TAB;break;
        case XKB_KEY_Up:key=VTERM_KEY_UP;break;
        case XKB_KEY_Down:key=VTERM_KEY_DOWN;break;
        case XKB_KEY_Left:key=VTERM_KEY_LEFT;break;
        case XKB_KEY_Right:key=VTERM_KEY_RIGHT;break;
        case XKB_KEY_Insert:key=VTERM_KEY_INS;break;
        case XKB_KEY_Delete:key=VTERM_KEY_DEL;break;
        case XKB_KEY_Home:key=VTERM_KEY_HOME;break;
        case XKB_KEY_End:key=VTERM_KEY_END;break;
        case XKB_KEY_Page_Up:key=VTERM_KEY_PAGEUP;break;
        case XKB_KEY_Page_Down:key=VTERM_KEY_PAGEDOWN;break;
        case XKB_KEY_F1 ... XKB_KEY_F12:key=VTERM_KEY_FUNCTION(1+sym-XKB_KEY_F1);break;
    }
    if (key) vterm_keyboard_key(term,key,mods&7);
    else if ((mods&4) && sym>=32 && sym<=126) vterm_keyboard_unichar(term,sym,mods&7);
    else if (scalar>=32) vterm_keyboard_unichar(term,scalar,mods&VTERM_MOD_ALT);
    else return;
    offset=0;
}
