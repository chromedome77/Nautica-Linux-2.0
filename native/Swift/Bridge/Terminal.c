// Linux PTY and libvterm ABI. Only the trusted Swift UI receives a master.
// The host validates the requested folder and selects a fixed interactive shell.
#include "Bridge.h"
#include <vterm.h>
#include <xkbcommon/xkbcommon-keysyms.h>
#include <sys/ioctl.h>
#include <sys/socket.h>
#include <sys/un.h>
#include <errno.h>
#include <fcntl.h>
#include <poll.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>
#include <termios.h>

extern void input(int type, int a, int b);
enum { FRAME_LIMIT=256*1024, HISTORY=2000, DESTINATIONS=256, MAX_URI=2048 };
// libvterm keeps glyphs but drops OSC 8 metadata. Track it only in sessions that
// actually receive links. An evicted id must never point at the next URL in its slot.
typedef struct {
    uint32_t *grid[2], active, last;
    struct { uint32_t id; char *uri; } targets[DESTINATIONS];
    char fragment[MAX_URI+1];
    size_t used;
    int pushed;
} Links;
// One window: its shell, its screen and what has scrolled away. The window number is the place in the list.
typedef struct {
    int request, master, rows, cols;
    int node;                    // 1 a job's terminal, 2 while it runs: the request then stays open for its end
    int light,custom,paper,ink,accent,alternate_shell;
    VTerm *term;
    VTermScreen *screen;
    int visible, alternate, mouse, offset, head, count, busy;
    Links *links;
    struct { int cols, wraps; VTermScreenCell *cells; uint32_t *links; } lines[HISTORY];
    char files[4096];
    char queue[131072], title[256], program[64], mark[80];
    size_t pending;
    char *frame;
    size_t held, prefix;
    double deadline;
} Session;
static Session *sessions[TERMINALS];
static Session *cur;            // the one that the calls below are about
static int desktop=-1,hydra=-1;
static char news[32768];
const char *terminal_news(void) {return news;}
static int catalog=-1;
static char models[32768];

static int ink(Session *t) {return t->custom ? t->ink:t->light ? 0x1d1d22:0xe1e6ef;}
static int paper(Session *t) {return t->custom ? t->paper:t->light ? 0xffffff:0x14171d;}
int terminal_paper(void) {return cur ? paper(cur):0x14171d;}
static void link_fragment(Session *t,VTermStringFragment frag) {
    if (!t->links) t->links=calloc(1,sizeof(Links));
    Links *l=t->links;
    if (!l) return;
    if (frag.initial) {l->active=0;l->used=0;}
    if (l->used>MAX_URI || frag.len>MAX_URI-l->used) {l->used=MAX_URI+1;return;}
    if (frag.len) memcpy(l->fragment+l->used,frag.str,frag.len);
    l->used+=frag.len;
    if (!frag.final) return;
    for (size_t i=0;i<l->used;i++)
        if ((unsigned char)l->fragment[i]<32 || l->fragment[i]==127) return;
    l->fragment[l->used]=0;
    char *uri=strchr(l->fragment,';');
    if (!uri || !*++uri || l->last==UINT32_MAX) return;
    if (!l->grid[t->alternate]) l->grid[t->alternate]=calloc(t->rows*t->cols,sizeof(uint32_t));
    if (!l->grid[t->alternate]) return;
    char *text=strdup(uri);
    if (!text) return;
    l->active=++l->last;
    unsigned slot=l->active%DESTINATIONS;
    free(l->targets[slot].uri);
    l->targets[slot].id=l->active;
    l->targets[slot].uri=text;
}
static int damage(VTermRect r,void *user) {
    Session *t=user;
    Links *l=t->links;
    if (!l || !l->grid[t->alternate]) return 1;
    l->pushed=0;
    uint32_t id=r.end_row-r.start_row==1 && r.end_col-r.start_col<=2 ? l->active:0;
    for (int y=r.start_row;y<r.end_row;y++)
        for (int x=r.start_col;x<r.end_col;x++) l->grid[t->alternate][y*t->cols+x]=id;
    return 1;
}
static int move_links(VTermRect dest,VTermRect src,void *user) {
    Session *t=user;
    Links *l=t->links;
    if (!l || !l->grid[t->alternate]) return 1;
    l->pushed=0;
    uint32_t *grid=l->grid[t->alternate];
    int rows=dest.end_row-dest.start_row;
    for (int n=0;n<rows;n++) {
        int i=dest.start_row>src.start_row ? rows-n-1:n;
        memmove(grid+(dest.start_row+i)*t->cols+dest.start_col,
                grid+(src.start_row+i)*t->cols+src.start_col,(dest.end_col-dest.start_col)*sizeof(*grid));
    }
    return 1;
}
static int push(int n, const VTermScreenCell *cells, void *user) {
    Session *t=user;
    VTermScreenCell *copy=malloc(n*sizeof(*copy));
    if (!copy) return 0;
    memcpy(copy,cells,n*sizeof(*copy));
    free(t->lines[t->head].cells);
    free(t->lines[t->head].links);
    t->lines[t->head].links=NULL;
    Links *l=t->links;
    if (l && l->grid[0] && !t->alternate && l->pushed<t->rows && n==t->cols) {
        uint32_t *ids=l->grid[0]+l->pushed++*n;
        for (int i=0;i<n;i++) if (ids[i]) {
            uint32_t *saved=malloc(n*sizeof(*ids));
            if (saved) t->lines[t->head].links=memcpy(saved,ids,n*sizeof(*ids));
            break;
        }
    }
    const VTermLineInfo *info=vterm_state_get_lineinfo(vterm_obtain_state(t->term),0);
    // libvterm has already shifted the line flags. Row zero is the next line.
    t->lines[t->head].wraps=info && info->continuation;
    t->lines[t->head].cells=copy; t->lines[t->head].cols=n;
    t->head=(t->head+1)%HISTORY;
    if (t->count<HISTORY) ++t->count;
    if (t->offset && t->offset<t->count) ++t->offset;
    return 1;
}
static int pop(int n, VTermScreenCell *cells, void *user) {
    Session *t=user;
    if (!t->count) return 0;
    t->head=(t->head+HISTORY-1)%HISTORY;
    --t->count;
    if (t->offset>t->count) t->offset=t->count;
    int used=t->lines[t->head].cols<n ? t->lines[t->head].cols:n;
    memcpy(cells,t->lines[t->head].cells,used*sizeof(*cells));
    for (int i=used;i<n;i++) cells[i]=(VTermScreenCell){.width=1,
        .fg.type=VTERM_COLOR_DEFAULT_FG,.bg.type=VTERM_COLOR_DEFAULT_BG};
    free(t->lines[t->head].links); t->lines[t->head].links=NULL;
    free(t->lines[t->head].cells); t->lines[t->head].cells=NULL;
    return 1;
}
static int clear_history(void *user) {
    Session *t=user;
    for (int i=0;i<HISTORY;i++) {
        free(t->lines[i].cells);t->lines[i].cells=NULL;
        free(t->lines[i].links);t->lines[i].links=NULL;
    }
    t->head=t->count=t->offset=0;
    return 1;
}
static void piece(char *into,size_t size,VTermStringFragment frag) {
    if (frag.initial) *into=0;
    size_t used=strlen(into),n=frag.len<size-1-used ? frag.len:size-1-used;
    memcpy(into+used,frag.str,n);
    into[used+n]=0;
}
static int property(VTermProp prop, VTermValue *value, void *user) {
    Session *t=user;
    if (prop==VTERM_PROP_TITLE) piece(t->title,sizeof t->title,value->string);
    if (prop==VTERM_PROP_CURSORVISIBLE) t->visible=value->boolean;
    if (prop==VTERM_PROP_MOUSE) t->mouse=value->number;
    if (prop==VTERM_PROP_ALTSCREEN) {t->alternate=value->boolean;t->offset=0;}
    return 1;
}
static void output(const char *bytes, size_t len, void *user) {
    Session *t=user;
    if (len>sizeof(t->queue)-t->pending) return;
    memcpy(t->queue+t->pending,bytes,len);
    t->pending+=len;
}
static int query(int code,VTermStringFragment frag,void *user) {
    Session *t=user;
    if (code==8) {link_fragment(t,frag);return 1;}
    if (code==133) {            // the prompt says where a command begins and ends, see terminal_service.py
        piece(t->mark,sizeof t->mark,frag);
        if (!frag.final) return 1;
        t->busy=*t->mark=='C';
        snprintf(t->program,sizeof t->program,"%s",t->busy && t->mark[1]==';' ? t->mark+2:"");
        return 1;
    }
    if (!frag.initial || !frag.final || frag.len!=1 || *frag.str!='?') return 0;
    if (code!=10 && code!=11) return 0;
    int c=code==10 ? ink(t):paper(t);
    char reply[48];
    snprintf(reply,sizeof reply,"\033]%d;rgb:%02x%02x/%02x%02x/%02x%02x\033\\",code,c>>16,c>>16,c>>8&255,c>>8&255,c&255,c&255);
    output(reply,strlen(reply),t);
    return 1;
}
static const VTermScreenCallbacks callbacks={.damage=damage,.moverect=move_links,.settermprop=property,.sb_pushline=push,.sb_popline=pop,.sb_clear=clear_history};
static const VTermStateFallbacks fallbacks={.osc=query};

int terminal_select(int id) {
    cur=id>=0 && id<TERMINALS ? sessions[id]:NULL;
    return cur!=NULL;
}
void terminal_theme(int light,int bg,int fg,int accent) {
    if (!cur) return;
    cur->light=light;cur->custom=bg>=0;
    cur->paper=bg;cur->ink=fg;cur->accent=accent;
}
int terminal_running(void) {return cur && cur->master>=0;}
// Some interactive readers own the document address and only send a styled label.
int terminal_click_label(int row,int col) {
    if (!terminal_running() || !cur->mouse || cur->offset || row<0 || col<0 ||
        row>=cur->rows || col>=cur->cols || cur->pending+128>sizeof cur->queue) return 0;
    vterm_mouse_move(cur->term,row,col,VTERM_MOD_NONE);
    vterm_mouse_button(cur->term,1,true,VTERM_MOD_NONE);
    vterm_mouse_button(cur->term,1,false,VTERM_MOD_NONE);
    return 1;
}
int terminal_busy(void) {
    if (cur && cur->node) return cur->node==2 || cur->request>=0;
    if (!terminal_running()) return 0;
    if (cur->alternate_shell) {
        pid_t fg=tcgetpgrp(cur->master);
        return fg>0 && fg!=tcgetsid(cur->master);
    }
    return cur->busy;
}
const char *terminal_title(void) {return cur ? cur->title:"";}
const char *terminal_files(void) {return cur ? cur->files:"";}
const char *terminal_program(void) {return cur ? cur->program:"";}
void terminal_close(void) {
    if (!cur) return;
    if (cur->request>=0) close(cur->request);
    if (cur->master>=0) close(cur->master);
    if (cur->term) vterm_free(cur->term);
    clear_history(cur);
    if (cur->links) {
        for (int i=0;i<DESTINATIONS;i++) free(cur->links->targets[i].uri);
        free(cur->links->grid[0]);free(cur->links->grid[1]);free(cur->links);
    }
    for (int i=0;i<TERMINALS;i++) if (sessions[i]==cur) sessions[i]=NULL;
    free(cur->frame);
    free(cur);
    cur=NULL;
}
static int ask(const char *what) {
    int fd=socket(AF_UNIX,SOCK_SEQPACKET|SOCK_CLOEXEC|SOCK_NONBLOCK,0);
    struct sockaddr_un address={.sun_family=AF_UNIX,.sun_path="/run/console/control"};
    if (fd<0) return -1;
    if (connect(fd,(struct sockaddr *)&address,sizeof address) || send(fd,what,strlen(what),MSG_NOSIGNAL)!=(ssize_t)strlen(what)) {
        close(fd);return -1;
    }
    return fd;
}
int terminal_gnome(void) {
    if (desktop>=0) return 0;
    desktop=ask("gnome");
    return desktop>=0;
}
int terminal_hydra(void) {
    if (hydra<0) hydra=ask("hydra");
    return hydra>=0;
}
int terminal_list_models(void) {
    if (catalog<0) {
        models[0]=0;
        catalog=ask("models");
    }
    return catalog>=0;
}
const char *terminal_models(void) {return models;}
static void screen_for(Session *t) {
    t->visible=1;
    t->term=vterm_new(t->rows,t->cols);
    vterm_set_utf8(t->term,1);
    t->screen=vterm_obtain_screen(t->term);
    vterm_screen_enable_altscreen(t->screen,1);
    vterm_screen_set_callbacks(t->screen,&callbacks,t);
    vterm_screen_set_unrecognised_fallbacks(t->screen,&fallbacks,t);
    vterm_screen_reset(t->screen,1);
    vterm_output_set_callback(t->term,output,t);
}
// A new window with a shell of its own. Returns its number, or -1. It is the selected one then.
// folder: where the shell begins, seen from Native's folder. Empty: the home folder.
int terminal_open(int r,int c,const char *folder,const char *shell) {
    char what[4096];
    int length=*shell ? snprintf(what,sizeof what,"profile\n%s\n%s",shell,folder):snprintf(what,sizeof what,*folder ? "shell\n%s":"shell",folder);
    if (length<0 || length>=(int)sizeof what) return -1;
    for (int i=0;i<TERMINALS;i++) {
        if (sessions[i]) continue;
        Session *t=calloc(1,sizeof *t);
        if (!t) return -1;
        t->master=-1;t->rows=r;t->cols=c;
        t->alternate_shell=*shell && strcmp(shell,"bash");
        t->request=ask(what);
        if (t->request<0) {free(t);return -1;}
        screen_for(t);
        sessions[i]=cur=t;
        return i;
    }
    return -1;
}
// A renderer may inspect every terminal on any desktop redraw. Keeping an
// incomplete synchronized update out of libvterm also keeps its cursor and
// links in step with the last visible frame.
static void finish_frame(Session *t) {
    t->deadline=0;
    if (!t->held) return;
    vterm_input_write(t->term,t->frame,t->held);
    t->held=0;
    vterm_screen_flush_damage(t->screen);
    dirty();
}
static void receive(Session *t,const char *bytes,size_t n) {
    // libvterm consumes DEC mode 2026 without calling its CSI fallback.
    // Match across PTY reads and pass the original bytes through exactly once.
    static const char mode[]="\033[?2026";
    size_t ready=0;
    double deadline=t->deadline;
    for (size_t i=0;i<n;i++) {
        if (!t->prefix) {
            const char *escape=memchr(bytes+i,'\033',n-i);
            if (!escape) break;
            i=escape-bytes;
        }
        if (t->prefix==sizeof mode-1) {
            t->prefix=0;
            if (bytes[i]=='h' && !deadline) {
                ready=i+1;
                deadline=frame_time()+1;
            } else if (bytes[i]=='l') deadline=0;
        }
        if (bytes[i]==mode[t->prefix]) t->prefix++;
        else t->prefix=bytes[i]=='\033';
    }
    if (!deadline) ready=n;
    if (ready) {
        finish_frame(t);
        vterm_input_write(t->term,bytes,ready);
        dirty();
    }
    t->deadline=deadline;
    if (n==ready) return;
    if (!t->frame) t->frame=malloc(FRAME_LIMIT);
    if (!t->frame || n-ready>FRAME_LIMIT-t->held) {
        finish_frame(t);
        vterm_input_write(t->term,bytes+ready,n-ready);
        dirty();
        return;
    }
    memcpy(t->frame+t->held,bytes+ready,n-ready);
    t->held+=n-ready;
}
void terminal_size(int r,int c) {
    if (!cur || r<2 || r>200 || c<4 || c>480) return;
    if (r==cur->rows && c==cur->cols) return;
    finish_frame(cur);
    if (cur->links) {
        // Resizing can reflow rows. Never keep hit regions at stale coordinates.
        for (int i=0;i<2;i++) {free(cur->links->grid[i]);cur->links->grid[i]=NULL;}
        cur->links->active=cur->links->pushed=0;
    }
    cur->rows=r; cur->cols=c;
    vterm_set_size(cur->term,r,c);
    if (cur->master>=0) ioctl(cur->master,TIOCSWINSZ,&(struct winsize){.ws_row=r,.ws_col=c});
}
// A window for a job: nothing runs in it until terminal_node. Returns its number, or -1.
int terminal_blank(int r,int c) {
    for (int i=0;i<TERMINALS;i++) {
        if (sessions[i]) continue;
        Session *t=calloc(1,sizeof *t);
        if (!t) return -1;
        t->master=t->request=-1;t->rows=r;t->cols=c;t->node=1;
        screen_for(t);
        sessions[i]=cur=t;
        return i;
    }
    return -1;
}
// Hanging up is what tells the service to end the job.
void terminal_node_stop(void) {
    if (!cur || !cur->node) return;
    if (cur->request>=0) close(cur->request);
    if (cur->master>=0) close(cur->master);
    cur->request=cur->master=-1;cur->node=1;cur->pending=0;
}
int terminal_node(const char *what) {
    if (!cur || !cur->node) return 0;
    terminal_node_stop();
    vterm_screen_reset(cur->screen,1);
    cur->request=ask(what);
    return cur->request>=0;
}
static int answer(int *from,char *data,size_t capacity) {
    struct iovec vec={data,capacity-1};
    union { struct cmsghdr header; char bytes[CMSG_SPACE(sizeof(int))]; } control;
    struct msghdr msg={.msg_iov=&vec,.msg_iovlen=1,.msg_control=&control,.msg_controllen=sizeof(control)};
    ssize_t n=recvmsg(*from,&msg,MSG_CMSG_CLOEXEC);
    close(*from);*from=-1;
    struct cmsghdr *h=n>0 ? CMSG_FIRSTHDR(&msg):NULL;
    if (!h || h->cmsg_level!=SOL_SOCKET || h->cmsg_type!=SCM_RIGHTS || h->cmsg_len!=CMSG_LEN(sizeof(int))) return -1;
    int fd;
    memcpy(&fd,CMSG_DATA(h),sizeof fd);
    if (msg.msg_flags & MSG_TRUNC) {close(fd);return -1;}
    return fd;
}
static void reply(int id) {
    Session *t=sessions[id];
    char data[4+sizeof t->files]={0};
    int kept=t->node ? fcntl(t->request,F_DUPFD_CLOEXEC,3):-1;
    int fd=answer(&t->request,data,sizeof data);
    if (fd>=0 && !strcmp(data,"pty") && isatty(fd) && fcntl(fd,F_SETFL,O_NONBLOCK)==0) {
        memcpy(t->files,data+4,sizeof t->files);
        t->master=fd;
        if (t->node) {t->request=kept;t->node=2;}
        ioctl(fd,TIOCSWINSZ,&(struct winsize){.ws_row=t->rows,.ws_col=t->cols});
        input(20,id,1);
        return;
    }
    if (fd>=0) close(fd);
    if (kept>=0) close(kept);
    input(20,id,!strcmp(data,"folder") ? 4:0);
}
static void say(Session *t,const char *text) {
    vterm_input_write(t->term,text,strlen(text));
    vterm_screen_flush_damage(t->screen);
}
void terminal_say(const char *text) {if (cur) say(cur,text);}
int terminal_watch(struct pollfd *fds,int timeout) {
    fds[0]=(struct pollfd){.fd=desktop,.events=POLLIN};
    fds[1+2*TERMINALS]=(struct pollfd){.fd=hydra,.events=POLLIN};
    fds[TERMINAL_FDS-1]=(struct pollfd){.fd=catalog,.events=POLLIN};
    for (int i=0;i<TERMINALS;i++) {
        Session *t=sessions[i];
        if (t && t->deadline) {
            double left=t->deadline-frame_time();
            if (left<=0) {finish_frame(t);timeout=0;}
            else if (left*1000<timeout) timeout=(int)(left*1000+0.999);
        }
        fds[1+2*i]=(struct pollfd){.fd=t ? t->request:-1,.events=POLLIN};
        fds[2+2*i]=(struct pollfd){.fd=t ? t->master:-1,.events=POLLIN|(t && t->pending ? POLLOUT:0)};
    }
    return timeout;
}
// The service says how the job ended, after its last output. Read that before the terminal closes.
static void node_ended(int id) {
    Session *t=sessions[id];
    char bytes[16384];
    int status=255;
    ssize_t size=recv(t->request,news,sizeof news-1,0);
    news[size>0 ? size:0]=0;
    if (!strncmp(news,"live ",5)) {memmove(news,news+5,strlen(news+5)+1);input(20,id,2);return;}
    sscanf(news,"ended %d",&status);
    char *rest=strchr(news,'\n');
    if (rest) memmove(news,rest+1,strlen(rest)); else *news=0;
    for (int i=0;t->master>=0 && i<64;i++) {
        ssize_t n=read(t->master,bytes,sizeof bytes);
        if (n<=0) break;
        receive(t,bytes,n);
    }
    finish_frame(t);
    vterm_screen_flush_damage(t->screen);
    Session *before=cur;
    cur=t;terminal_node_stop();cur=before;
    input(20,id,100+status);
}
static void serve(int id,struct pollfd *fds) {
    Session *t=sessions[id];
    if (t && t->node==2 && t->request>=0 && fds[0].fd==t->request && fds[0].revents) {node_ended(id);return;}
    if (t && t->request>=0 && fds[0].fd==t->request && fds[0].revents) {reply(id);return;}
    if (!t || t->master<0 || fds[1].fd!=t->master || !fds[1].revents) return;
    if (t->pending && (fds[1].revents&POLLOUT)) {
        ssize_t n=write(t->master,t->queue,t->pending);
        if (n>0) {t->pending-=n; memmove(t->queue,t->queue+n,t->pending);}
    }
    if (fds[1].revents & (POLLIN|POLLHUP|POLLERR)) {
        // Bound the work between frames even for a continuous output stream.
        char bytes[16384];
        for (int i=0;i<4;i++) {
            ssize_t n=read(t->master,bytes,sizeof bytes);
            if (n>0) {receive(t,bytes,n);continue;}
            if (n<0 && (errno==EAGAIN || errno==EINTR)) break;
            finish_frame(t);
            close(t->master);t->master=-1;t->busy=0;t->pending=0;
            if (t->node) return;
            say(t,"\r\n[Process completed]\r\n");
            input(20,id,3);
            return;
        }
        vterm_screen_flush_damage(t->screen);
    }
}
void terminal_dispatch(struct pollfd *fds) {
    if (desktop>=0 && fds[0].fd==desktop && fds[0].revents) {
        char data[16]={0};
        int fd=answer(&desktop,data,sizeof data);
        if (fd>=0) close(fd);
        input(20,-1,!strcmp(data,"started") ? 1:!strcmp(data,"running") ? 2:0);
    }
    struct pollfd *list=fds+TERMINAL_FDS-1;
    if (catalog>=0 && list->fd==catalog && list->revents) {
        ssize_t n=recv(catalog,models,sizeof models,MSG_TRUNC);
        models[n>0 && n<(ssize_t)sizeof models ? n:0]=0;
        close(catalog);catalog=-1;
        input(20,-3,0);
    }
    for (int i=0;i<TERMINALS;i++) serve(i,fds+1+2*i);
    if (hydra>=0 && fds[1+2*TERMINALS].fd==hydra && fds[1+2*TERMINALS].revents) {
        ssize_t n=recv(hydra,news,sizeof news-1,0);
        if (n<=0) {
            if (n<0 && errno==EAGAIN) return;
            close(hydra);hydra=-1;return;
        }
        news[n]=0;
        input(20,-2,0);
    }
}
int terminal_history(void) {return !cur || cur->alternate ? 0:cur->count;}
int terminal_scroll(int change) {
    if (!cur) return 0;
    cur->offset+=change;
    if (cur->offset<0) cur->offset=0;
    if (cur->offset>terminal_history()) cur->offset=terminal_history();
    return cur->offset;
}
void terminal_clear(void) {
    if (!terminal_running() || cur->alternate) return;
    clear_history(cur);
    output("\014",1,cur);       // the shell draws its prompt again at the top
}
int terminal_cursor(void) {
    if (!terminal_running() || !cur->visible || cur->offset) return -1;
    VTermPos pos;
    vterm_state_get_cursorpos(vterm_obtain_state(cur->term),&pos);
    return pos.row*cur->cols+pos.col;
}
static int rgb(VTermColor c) {
    if (VTERM_COLOR_IS_DEFAULT_FG(&c)) return ink(cur);
    if (VTERM_COLOR_IS_DEFAULT_BG(&c)) return terminal_paper();
    if (VTERM_COLOR_IS_INDEXED(&c) && c.indexed.idx<16) {
        static const int palette[2][16]={
            {0x272c36,0xff807e,0x88d9a5,0xeac17e,0x82bbff,0xbca6ec,0x63dbc6,0xd5dce7,0x8a95a8,0xffa29b,0xa6edbf,0xffdb97,0xa0d0ff,0xd5c1ff,0x91ecdf,0xffffff},
            {0x1d1d22,0xbd343e,0x237442,0x916000,0x125db6,0x7651ac,0x00766e,0xc9c9cf,0x676e7c,0xd03842,0x22804a,0xa36800,0x126adc,0x8c45b3,0x087785,0xffffff}};
        if (cur->custom && (c.indexed.idx==4 || c.indexed.idx==12)) return cur->accent;
        return palette[cur->light][c.indexed.idx];
    }
    vterm_screen_convert_color_to_rgb(cur->screen,&c);
    return c.rgb.red<<16 | c.rgb.green<<8 | c.rgb.blue;
}
int terminal_continuation(int row) {
    if (!cur || row<=0 || row>=cur->rows) return 0;
    if (row<=cur->offset) return cur->lines[(cur->head+HISTORY+row-1-cur->offset)%HISTORY].wraps;
    const VTermLineInfo *info=vterm_state_get_lineinfo(vterm_obtain_state(cur->term),row-cur->offset);
    return info && info->continuation;
}
const char *terminal_link(int row,int col) {
    if (!cur || !cur->links || row<0 || row>=cur->rows || col<0 || col>=cur->cols) return NULL;
    Links *l=cur->links;
    uint32_t id=0;
    if (row<cur->offset) {
        int i=(cur->head+HISTORY+row-cur->offset)%HISTORY;
        if (cur->lines[i].links && col<cur->lines[i].cols) id=cur->lines[i].links[col];
    } else if (l->grid[cur->alternate]) id=l->grid[cur->alternate][(row-cur->offset)*cur->cols+col];
    unsigned slot=id%DESTINATIONS;
    return id && l->targets[slot].id==id ? l->targets[slot].uri:NULL;
}
TerminalCell terminal_cell(int row,int col) {
    TerminalCell result={.background=terminal_paper(),.width=1};
    if (!cur || row<0 || row>=cur->rows || col<0 || col>=cur->cols) return result;
    VTermScreenCell cell={0};
    if (row<cur->offset) {
        int i=(cur->head+HISTORY+row-cur->offset)%HISTORY;
        if (col>=cur->lines[i].cols || !cur->lines[i].cells) return result;
        cell=cur->lines[i].cells[col];
    } else if (!vterm_screen_get_cell(cur->screen,(VTermPos){row-cur->offset,col},&cell)) return result;
    if (!cell.attrs.conceal && cell.chars[0]!=UINT32_MAX) memcpy(result.chars,cell.chars,sizeof result.chars);
    result.foreground=rgb(cell.attrs.reverse ? cell.bg:cell.fg);
    result.background=rgb(cell.attrs.reverse ? cell.fg:cell.bg);
    result.bold=cell.attrs.bold;result.underline=cell.attrs.underline;
    result.width=cell.width;result.font=cell.attrs.font;
    return result;
}
int terminal_paste(const char *text) {
    if (!terminal_running() || strlen(text)+16>sizeof(cur->queue)-cur->pending) return 0;
    cur->offset=0;
    vterm_keyboard_start_paste(cur->term);
    output(text,strlen(text),cur);
    vterm_keyboard_end_paste(cur->term);
    return 1;
}
int terminal_key(uint32_t sym,uint32_t scalar,int mods) {
    if (!terminal_running()) return 0;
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
    if (key) vterm_keyboard_key(cur->term,key,mods&7);
    else if ((mods&4) && sym>=32 && sym<=126) vterm_keyboard_unichar(cur->term,sym,mods&7);
    else if (scalar>=32) vterm_keyboard_unichar(cur->term,scalar,mods&VTERM_MOD_ALT);
    else return 0;
    cur->offset=0;
    return 1;
}
